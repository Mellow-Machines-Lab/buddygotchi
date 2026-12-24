import Foundation
import LinkKit
import MellowHarness
import XCTest
@testable import BoopDevKit
@testable import BoopKit

/// The one place that plays a Moment (`MomentPlayer`): a written line gets
/// its sound, waits for the board, and plays with its Moment or not at all.
final class MomentPlayerTests: XCTestCase {
    /// A speech service that answers as it's told, `after` some seconds.
    final class Scripted: SpeechModel, @unchecked Sendable {
        let after: TimeInterval, refusal: SpeechRefusal?
        let lock = NSLock()
        var asked: [SpokenLine] = []

        init(after: TimeInterval = 0, refusal: SpeechRefusal? = nil) {
            self.after = after
            self.refusal = refusal
        }

        func id(as voice: VoiceCard) -> String { "scripted/one" }

        func speak(_ line: SpokenLine, as voice: VoiceCard) async throws -> Sound {
            lock.withLock { asked.append(line) }
            try await Task.sleep(nanoseconds: UInt64(after * 1_000_000_000))
            if let refusal { throw refusal }
            return Sound(audio: Data(line.words.utf8), by: id(as: voice))
        }
    }

    /// A player on a fake board. What the board got and what was heard, in order.
    final class Rig: @unchecked Sendable {
        let home = DispatchQueue(label: "player"), board = FakeTransport(), clock = VirtualClock(0)
        let reactions = Reactions()
        let link: DeviceLink
        let speech: Scripted
        let lock = NSLock()
        private var heardLines: [String] = [], answers: [MomentPlayer.Voiced] = [], troubles: [String?] = []
        private(set) var player: MomentPlayer!

        init(_ speech: Scripted = Scripted(), deadline: TimeInterval = 5, connected: Bool = true) {
            self.speech = speech
            link = BoopDevice.link(board)
            board.start(onLine: { [weak self] line in self?.home.async { [weak self] in
                            guard let self else { return }
                            _ = link.receive(line, now: clock.now)
                        } },
                        onConnection: { [weak self] up in self?.home.async { [weak self] in
                            guard let self else { return }
                            link.connection(up, now: clock.now)
                        } })
            player = MomentPlayer(home: home, clock: { [clock] in clock.now }, log: { _ in }, board: { [unowned self] in (link, reactions) },
                                  onCall: { false }, volume: { 0 }, busy: { _ in })
            player.speaker = LiveSpeaker(card: .example, key: { "k" }, model: speech, deadline: deadline,
                                         trouble: { [unowned self] t in lock.withLock { troubles.append(t) } })
            player.sounds = SoundPlayer(card: .example, onMac: { [unowned self] data, _ in
                lock.withLock { heardLines.append(String(decoding: data, as: UTF8.self)) }
            })
            if connected {
                board.onConnection?(true)
                eventually("the board's hello") { home.sync { link.hello != nil } }
            }
        }

        var heard: [String] { lock.withLock { heardLines } }
        var voiced: [MomentPlayer.Voiced] { lock.withLock { answers } }
        var trouble: String? { lock.withLock { troubles.last ?? nil } }

        /// Says `line` as the writer's: its voice, then its Moment.
        func say(_ line: String, over: Bool = false, until: Int64 = 12_000) {
            let spoken = SpokenLine(words: line, feeling: "smug")
            home.sync {
                player.voice(spoken, over: over, until: until) { [unowned self] voiced in
                    lock.withLock { answers.append(voiced) }
                    guard case .answered(.sound(let sound)) = voiced else { return }
                    var m = Moment(mood: "smug", loops: 1, sign: line)
                    m.voice = .line(spoken, sound)
                    player.play(rule: m)
                }
            }
        }

        func settle(_ seconds: TimeInterval = 0.4) {
            Thread.sleep(forTimeInterval: seconds)
            home.sync {}
        }

        /// The board's word on what it was sent.
        func ends(_ how: String, why: String? = nil) {
            board.endDos(how, why: why)
            home.sync {}
        }
    }

    /// The Moment goes to a free board at once, then its sound.
    func testTheSoundComesWithItsMoment() {
        let rig = Rig()
        rig.say("safari fixed")
        eventually("the Moment") { rig.board.dos.count == 1 }
        XCTAssertEqual(rig.heard, [], "the Moment first")
        eventually("its sound") { rig.heard == ["safari fixed"] }
        XCTAssertEqual(rig.speech.asked, [SpokenLine(words: "safari fixed", feeling: "smug")], "all the service gets")
    }

    /// While a Moment plays the line waits, sign and all, and goes as the
    /// board is free. A second line waits for the first.
    func testALineWaitsForTheBoard() {
        let rig = Rig()
        rig.home.sync { rig.player.play(rule: Moment(mood: "excited", loops: 2, sign: "shop is done!")) }
        rig.say("one")
        rig.settle()
        rig.say("two")
        rig.settle()
        XCTAssertEqual(rig.board.dos.count, 1)
        XCTAssertEqual(rig.heard, [])
        rig.ends("done")
        eventually("the first line") { rig.heard == ["one"] }
        rig.settle()
        XCTAssertEqual(rig.board.dos.count, 2, "one at a time")
        rig.ends("done")
        eventually("the second") { rig.heard == ["one", "two"] }
    }

    /// An invite holds its pose in silence, so a line plays over it, and so
    /// does one about what the board shows; any other is handed over at its
    /// time, to be dropped or shown.
    func testWhatALineDoesntWaitFor() {
        let rig = Rig()
        rig.home.sync { rig.player.play(rule: Moment(anim: "wake_up")) }
        rig.say("up top", over: true)
        eventually("said over it") { rig.heard == ["up top"] }
        rig.say("late one", until: 5000)
        rig.settle()
        XCTAssertEqual(rig.voiced.count, 1)
        rig.clock.now = 5000
        rig.home.sync { rig.player.tick() }
        XCTAssertEqual(rig.voiced.count, 2)
    }

    /// A Moment the board won't play has no sound.
    func testNoMomentNoSound() {
        let rig = Rig()
        rig.say("nobody sees this")
        eventually("the Moment") { rig.board.dos.count == 1 }
        rig.ends("skipped", why: "facedown")
        rig.settle(0.5)
        XCTAssertEqual(rig.heard, [])
    }

    /// Slow, refused and away: each its own answer, and nothing is heard.
    /// With no board the service isn't even asked.
    func testWhatGoesWrong() {
        let slow = Rig(Scripted(after: 3), deadline: 0.1)
        slow.say("slow")
        eventually("too late") { slow.voiced == [.answered(.late)] }
        XCTAssertNil(slow.trouble)
        let broke = Rig(Scripted(refusal: .outOfCredits))
        broke.say("broke")
        eventually("refused") { broke.voiced == [.answered(.refused)] }
        XCTAssertEqual(broke.trouble, SpeechRefusal.outOfCredits.words)
        let down = Rig(Scripted(refusal: .other(500)))
        down.say("down")
        eventually("a failure that passes") { down.voiced == [.answered(.late)] }
        let away = Rig(connected: false)
        away.say("away")
        XCTAssertEqual(away.voiced, [.away])
        XCTAssertEqual(away.speech.asked, [])
        for rig in [slow, broke, down, away] { XCTAssertEqual(rig.heard, []) }
    }

    /// The voice card is a strict shape, with no key in it, and the pack's fits.
    func testTheVoiceCard() throws {
        let card = try LiveLinesTests.card()
        XCTAssertNotNil(LiveSpeaker.services[card.service])
        try XCTAssertThrowsError(VoiceCard.read(["service": "elevenlabs", "model": "m", "voice": "v", "pitch": 1, "pace": 1, "key": "k"]))
        try XCTAssertThrowsError(VoiceCard.read(["service": "elevenlabs", "model": "m", "voice": "v", "pitch": 15, "pace": 1]))
        XCTAssertFalse(LiveSpeaker(card: VoiceCard(service: "other", model: "m", voice: "v", pitch: 1, pace: 1), key: { "k" }).ready)
    }
}
