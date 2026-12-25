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

        func speak(_ line: SpokenLine, as voice: VoiceCard) async throws -> Sound {
            lock.withLock { asked.append(line) }
            try await Task.sleep(nanoseconds: UInt64(after * 1_000_000_000))
            if let refusal { throw refusal }
            return Sound(audio: Data(line.words.utf8), by: "scripted/one")
        }
    }

    /// A player on a fake board. What the board got and what was heard, in order.
    final class Rig: @unchecked Sendable {
        let home = DispatchQueue(label: "player"), board = FakeTransport(), clock = VirtualClock(0)
        let reactions = Reactions()
        let link: DeviceLink
        let speech: Scripted
        let lock = NSLock()
        private var heardLines: [String] = [], answers: [LiveSpeaker.Answer] = [], troubles: [String?] = []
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
                                  onCall: { false }, volume: { 0 }, busy: { _ in }, clipMs: { ["hop": 2400, "reply-yes": 1200, "melt": 6200] })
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
        var voiced: [LiveSpeaker.Answer] { lock.withLock { answers } }
        var trouble: String? { lock.withLock { troubles.last ?? nil } }

        /// Says `line` as the writer's: its voice, then its Moment.
        func say(_ line: String, over: Bool = false, until: Int64 = 12_000) {
            let spoken = SpokenLine(words: line, feeling: "smug")
            home.sync {
                player.voice(spoken, over: over, until: until) { [unowned self] voiced in
                    lock.withLock { answers.append(voiced) }
                    guard case .sound(let sound) = voiced else { return }
                    player.play(Moment(thought: .init(face: "smug", loops: 1, voice: .line(spoken, sound), sign: line, low: true)))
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
        rig.home.sync { rig.player.play(Moment(mood: "excited", loops: 2, sign: "shop is done!")) }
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

    /// A first reaction moves, then only holds its face: the line takes
    /// its place once the move is over, and it counts as played.
    func testALineTakesThePlaceOfAHeldFace() {
        let rig = Rig(), handle = Pending()
        var ends: [Pending.End] = []
        handle.bind { ends.append($0) }
        var reaction = Moment(mood: "curious", loops: 2)
        reaction.reflex?.clip = "hop"
        rig.home.sync { rig.player.play(reaction, handle) }
        rig.say("go look, goblin")
        rig.settle()
        rig.clock.now = 2399
        rig.home.sync { rig.player.tick() }
        XCTAssertEqual(rig.board.dos.count, 1, "the hop goes on")
        rig.clock.now = 2400
        rig.home.sync { rig.player.tick() }
        eventually("the line") { rig.heard == ["go look, goblin"] }
        XCTAssertEqual(rig.board.dos.count, 2)
        XCTAssertTrue(rig.board.dos.last?.contains(#""play":"now""#) == true)
        rig.board.onLine?(FakeTransport.ended(FakeTransport.id(rig.board.dos[0]), "cut", "now"))
        rig.home.sync {}
        XCTAssertEqual(ends, [.done])
        // The line itself plays whole.
        rig.say("another")
        rig.clock.now = 10_000
        rig.settle()
        XCTAssertEqual(rig.board.dos.count, 2)
    }

    /// With another Moment behind the one that plays, a line waits for both.
    func testALineNeverPassesWhatWaits() {
        let rig = Rig()
        rig.home.sync {
            rig.player.play(Moment(mood: "curious", loops: 2, sign: "one"))
            rig.player.play(Moment(mood: "happy", loops: 2, sign: "two"))
        }
        rig.say("late")
        rig.settle()
        rig.clock.now = 4000
        rig.home.sync { rig.player.tick() }
        XCTAssertEqual(rig.board.dos.count, 2)
    }

    /// When a line may start over each kind of Moment.
    func testWhenAMomentSettles() throws {
        let clips = CharacterPack.active.clipMs
        XCTAssertGreaterThan(clips.count, 100)
        func ms(_ m: Moment, _ change: (inout Moment) -> Void = { _ in }) -> Int? {
            var m = m
            change(&m)
            return m.settlesMs(clips)
        }
        let face = Moment(mood: "happy", loops: 3)
        XCTAssertEqual(ms(face), Moment.faceMs)
        XCTAssertEqual(ms(face) { $0.reflex?.clip = "ack-nod" }, clips["ack-nod"])
        XCTAssertEqual(ms(face) { $0.reflex?.move = "yes" }, clips["reply-yes"], "a reply's own clip")
        XCTAssertEqual(ms(face) { $0.reflex?.clip = "melt" }, clips["melt"], "a long one plays out")
        XCTAssertEqual(ms(face) { $0.reflex?.reason = "5 new invitations" }, Moment.readMs, "time to read it")
        XCTAssertEqual(ms(face) { $0.reflex?.sign = "hi" }, Moment.readMs)
        XCTAssertNil(ms(face) { $0.reflex?.clip = "no-such-clip" })
        for anim in ["task_complete", "reply_ready", "wake_up", "notice"] { XCTAssertNil(ms(Moment(anim: anim)), anim) }
        XCTAssertNil(ms(face) { $0.reflex?.gold = "level 4!" })
        XCTAssertNil(ms(face) { $0.reflex?.greeting = true })
        XCTAssertNil(ms(face) { $0.reflex?.request = 3 })
        XCTAssertNil(ms(face) { $0.thought = .init(voice: .line(SpokenLine(words: "hi", feeling: ""), nil)) })
        // Every clip a Moment can name is one the pack has, so none waits by mistake.
        let named = MomentRule.Greeting.allCases.flatMap(\.clips) + MomentRule.acknowledgements
        for clip in named { XCTAssertNotNil(clips["reply-" + clip] ?? clips[clip], clip) }
    }

    /// An invite holds its pose in silence, so a line plays over it, and so
    /// does one about what the board shows; any other is handed over at its
    /// time, to be dropped or shown.
    func testWhatALineDoesntWaitFor() {
        let rig = Rig()
        rig.home.sync { rig.player.play(Moment(anim: "wake_up")) }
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
        eventually("too late") { slow.voiced == [.late] }
        XCTAssertNil(slow.trouble)
        let broke = Rig(Scripted(refusal: .outOfCredits))
        broke.say("broke")
        eventually("refused") { broke.voiced == [.refused] }
        XCTAssertEqual(broke.trouble, SpeechRefusal.outOfCredits.words)
        let down = Rig(Scripted(refusal: .other(500)))
        down.say("down")
        eventually("a failure that passes") { down.voiced == [.late] }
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
