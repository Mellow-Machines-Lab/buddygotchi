import AgentHooks
import CoreBluetooth
import Foundation
import LinkKit
import XCTest
@testable import BoopKit

/// Plays Boop's device over a fake transport, as
/// linkkit/device's kit does: records what the link sends, says `hello`
/// when the app speaks on a link where the device doesn't count it as
/// there yet (for Bluetooth, its first line since connecting) and whenever
/// the app asks with its own `hello`, and lets a test send the device's
/// lines. LinkKit's own tests (`linkkit/Tests`) cover the link, its ids and
/// its transports.
final class FakeTransport: Transport, @unchecked Sendable {
    /// Boop's device, playing every name the app sends, with the app's
    /// voice file.
    static let hello = #"{"t":"hello","kit":1,"app":"boop","id":"b00p-54fe","fw":"1.0.0","does":["react","task_complete","reply_ready","wake_up","listening","stop_listening","notice","call"],"voice":"\#(Recording.voiceVersion)"}"#

    let lock = NSLock()
    var lines: [String] = []
    var onLine: (@Sendable (String) -> Void)?
    var onConnection: (@Sendable (Bool) -> Void)?
    /// `ble` plays the Bluetooth transport for the app.
    var name = "fake"
    var why: TransportTrouble?
    var trouble: TransportTrouble? { lock.withLock { why } }
    /// Plays Bluetooth's outbox, which paces what goes (`Transport.holdsBacklog`).
    var holds = false
    var holdsBacklog: Bool { holds }
    /// What the device says when the app first speaks on a link; nil says
    /// nothing. A `hello` also answers the app's ask; firmware from before
    /// the kit, which says `status`, ignores the ask.
    var greeting: String? = FakeTransport.hello
    /// Whether the device sees the link drop, so the app's next line is new
    /// to it (a Bluetooth connect). False plays a device that still counts
    /// the app as there: an app relaunched within 30 s over USB, or one
    /// taking over the Bluetooth link macOS kept.
    var seesDrops = true
    /// The link is up, and the device counts the app as there on it.
    var up = false
    var heard = false
    /// Bytes this transport says still wait to go out.
    var waiting = 0
    var backlog: Int { lock.withLock { waiting } }

    func start(onLine: @escaping @Sendable (String) -> Void, onConnection: @escaping @Sendable (Bool) -> Void) {
        self.onLine = onLine
        self.onConnection = { [weak self] up in
            self?.lock.withLock {
                self?.up = up
                if self?.seesDrops == true { self?.heard = false }
            }
            onConnection(up)
        }
    }

    func send(_ line: String) {
        let reply = lock.withLock { () -> String? in
            lines.append(line)
            guard up, let greeting = self.greeting else { return nil }
            let new = !heard
            heard = true
            let asked = line == Wire.hello && greeting.hasPrefix(#"{"t":"hello""#)
            return new || asked ? greeting : nil
        }
        if let reply { onLine?(reply) }
    }

    func reconnect() {}
    func stop() {}

    var sent: [String] { lock.withLock { lines } }
    func types() -> [String] {
        sent.compactMap { (try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any])?["t"] as? String }
    }

    /// The `do` lines sent, in order.
    var dos: [String] { sent.filter { $0.hasPrefix(#"{"t":"do""#) } }
    /// The `do` lines sent for `name`.
    func dos(_ name: String) -> [String] { dos.filter { $0.contains(#""name":"\#(name)""#) } }
    /// A `do` line's id.
    static func id(_ line: String) -> Int {
        (try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any])?["id"] as? Int ?? 0
    }

    var answered: Set<Int> = []

    /// Answers every `do` not answered yet with its `ended`, as the device
    /// does once it's over (linkkit/SPEC.md §4).
    func endDos(_ how: String = "done", why: String? = nil) {
        for id in dos.map(Self.id) where lock.withLock({ answered.insert(id).inserted }) {
            onLine?(Self.ended(id, how, why))
        }
    }

    /// The device's `ended` for `id`.
    static func ended(_ id: Int, _ how: String, _ why: String? = nil) -> String {
        #"{"t":"ev","kind":"ended","data":{"id":\#(id),"how":"\#(how)""# + (why.map { #","why":"\#($0)""# } ?? "") + "}}"
    }
}

func sampleSnapshot(busy: Int = 0) -> BoardState {
    BoardState(doing: busy > 0 ? "working" : "idle", mood: "happy", attn: nil, working: busy, vol: 6)
}

/// Boop's vocabulary on LinkKit: its `state` and `do` lines,
/// what its `hello` and taps mean, and the `--link` setting.
extension Moment {
    /// The `do` line the link sends for it, with `id` and `play`: what the
    /// device reads.
    func line(id: Int, play: Wire.Play, ttl: Int = Wire.defaultTTL) -> String {
        Wire.do(id: id, name: name, play: play, ttl: ttl, args: args)
    }
}

final class DeviceLinkTests: XCTestCase {

    /// The device's `hello` says who it is and which voice
    /// pack its card has; a tap names the brain's finish it landed on, when
    /// it only dipped the face; a hold on the needs-you screen names the request it
    /// showed, in a request's 32 bits.
    /// Three agents ending within 2 s each get their finish: a finish
    /// plays about 4 s on the board and waits up to 15 s for its turn
    /// (checked on the AMOLED: at 5 s the third went `skipped late`);
    /// anything else still waits 5 s, as a late one is worse than none.
    func testAFinishWaitsLongEnoughForTwoBeforeIt() {
        XCTAssertEqual(BoopDevice.ttl(Moment(anim: "task_complete", loops: 2, outcome: .success)), 15_000)
        XCTAssertEqual(BoopDevice.ttl(Moment(anim: "reply_ready", loops: 1)), 15_000)
        XCTAssertEqual(BoopDevice.ttl(Moment(anim: "wake_up", loops: 1)), BoopDevice.reactionTTL)
        var ring = Moment(mood: "happy", loops: 2)
        ring.reflex?.gold = "100 XP today"
        XCTAssertEqual(BoopDevice.ttl(ring), 60_000, "it comes once: it waits out the finishes ahead of it")
        XCTAssertGreaterThanOrEqual(BoopDevice.finishTTL, 2 * 5_000 + 2_000, "two finishes before it, sent 2 s apart")
    }

    func testWhatTheDeviceSays() throws {
        let hello = try XCTUnwrap({ if case .hello(let h) = Wire.decode(FakeTransport.hello) { h } else { nil } }())
        XCTAssertEqual(DeviceInfo(hello), DeviceInfo(id: "b00p-54fe", fw: "1.0.0", voice: Recording.voiceVersion))
        XCTAssertEqual(hello.app, BoopDevice.app)
        func tap(_ line: String) -> Int?? {
            guard case .event(let ev) = Wire.decode(line), ev.kind == "tap" else { return .none }
            return .some(BoopDevice.finish(tapped: ev))
        }
        XCTAssertEqual(tap(#"{"t":"ev","kind":"tap","did":"poked"}"#), .some(nil))
        XCTAssertEqual(tap(#"{"t":"ev","kind":"tap","did":"dip","data":{"on":42}}"#), .some(42))
        XCTAssertEqual(tap(#"{"t":"ev","kind":"tap","did":"dip","data":{"on":0}}"#), .some(nil), "no finish")
        XCTAssertEqual(tap(#"{"t":"ev","kind":"tap","did":"dip","data":{"on":"42"}}"#), .some(nil))
        XCTAssertEqual(Wire.decode(FakeTransport.ended(5, "cut", "tap")), .ended(Ended(id: 5, how: .cut, why: "tap")))
        func hold(_ line: String) -> Int?? {
            guard case .event(let ev) = Wire.decode(line), ev.kind == "gesture" else { return .none }
            return .some(BoopDevice.request(held: ev))
        }
        XCTAssertEqual(hold(#"{"t":"ev","kind":"gesture","did":"dismiss","data":{"attn":7}}"#), .some(7))
        XCTAssertEqual(hold(#"{"t":"ev","kind":"gesture","did":"dismiss"}"#), .some(nil))
        XCTAssertEqual(hold(#"{"t":"ev","kind":"gesture","did":"dismiss","data":{"attn":0}}"#), .some(nil))
        XCTAssertEqual(hold(#"{"t":"ev","kind":"gesture","did":"dismiss","data":{"attn":2147483648}}"#), .some(nil))
    }

    /// The rule: the board's `hello` says why it last restarted, and the
    /// log says so only when something went wrong (a crash, the watchdog,
    /// power sagging); a power-up, the button or a flash isn't news.
    func testTheLogSaysWhenTheBoardRestartedAfterTrouble() throws {
        func info(_ reset: String?) throws -> DeviceInfo {
            let line = reset.map { FakeTransport.hello.replacingOccurrences(of: "}", with: #","reset":"\#($0)"}"#) } ?? FakeTransport.hello
            guard case .hello(let hello) = Wire.decode(line) else { throw Refusal("no hello") }
            return DeviceInfo(hello)
        }
        let watchdog = try info("watchdog"), panic = try info("panic"), older = try info(nil)
        XCTAssertEqual(watchdog.reset, "watchdog")
        XCTAssertTrue(watchdog.logLines.contains("device: it restarted after a watchdog"))
        XCTAssertTrue(panic.logLines.contains("device: it restarted after a panic"))
        for ordinary in ["power", "button", "usb", "software"] {
            let lines = try info(ordinary).logLines
            XCTAssertEqual(lines.count, 1, ordinary)
        }
        XCTAssertNil(older.reset, "older firmware doesn't say")
    }

    /// Each reaction's `do`, with its name and its `args` in
    /// the protocol's order, every string escaped. A brain reaction with no
    /// animation is `react`, and still has a `say`: the reply that ends
    /// push-to-talk's listening. The longest one fits in a line.
    func testDoLinesMatchTheProtocol() throws {
        XCTAssertEqual(Moment(say: .done, mood: "proud", loops: 1).line(id: 558386700, play: .next),
                       #"{"t":"do","id":558386700,"name":"react","play":"next","ttl":5000,"args":{"say":{"take":"word.success.done__happy"},"mood":"proud","loops":1}}"#)
        XCTAssertEqual(Moment(say: .init(takes: []), mood: "calm", loops: 1).line(id: 5, play: .next),
                       #"{"t":"do","id":5,"name":"react","play":"next","ttl":5000,"args":{"say":{},"mood":"calm","loops":1}}"#)
        XCTAssertEqual(Moment(anim: "notice").line(id: 9, play: .ifFree), #"{"t":"do","id":9,"name":"notice","play":"if_free"}"#)
        let finish = Moment(anim: "task_complete", say: .done, mood: "proud",
                                  who: .init(agent: "claude", thread: "api"), outcome: .success)
        XCTAssertEqual(finish.line(id: 558386703, play: .next),
                       #"{"t":"do","id":558386703,"name":"task_complete","play":"next","ttl":5000,"args":{"outcome":"success","who":{"agent":"claude","thread":"api"},"say":{"take":"word.success.done__happy"},"mood":"proud"}}"#)
        // A finish names whose turn it was, the thread cut as names are and
        // escaped; the thread it opens isn't sent.
        let quoted = Moment(anim: "reply_ready",
                                  who: .init(agent: "codex", thread: #"fix "nav"\"#, opens: ThreadRef(agent: "codex", session: "s")))
        XCTAssertEqual(quoted.args.json, #"{"who":{"agent":"codex","thread":"fix \"nav\"\\"}}"#)
        XCTAssertEqual(Moment.Who(agent: "claude", thread: "claude/cheer-animation-thread-codex-and-the-rest-of-it").thread,
                       "claude/cheer-animation-thread-codex-and-the-res…")
        let byLength = Recording.all.sorted { $0.id.utf8.count > $1.id.utf8.count }
        let longest = Moment.Say(takes: [byLength[0], byLength[1]])
        let longestWho = Moment.Who(agent: "claude", thread: String(repeating: "\"", count: BoardState.maxThreadBytes))
        XCTAssertLessThanOrEqual(Moment(anim: "task_complete", say: longest, mood: "determined", loops: Moment.maxLoops,
                                              who: longestWho, outcome: .failure)
                                     .line(id: Wire.maxId, play: .next).utf8.count, Wire.maxLine)
    }

    /// linkkit/SPEC.md §5–6 in Boop's words: the link asks for the device's
    /// `hello` and sends the latest `state` when it connects, answers the
    /// `hello` with the `state`, and takes only Boop's firmware. Firmware
    /// too old for the kit still gets its `state` but no `do`, and the
    /// popover says to flash it.
    func testTheLinkTakesBoopsFirmware() throws {
        let transport = FakeTransport()
        transport.start(onLine: { _ in }, onConnection: { _ in })
        let link = BoopDevice.link(transport)
        link.update(state: sampleSnapshot(busy: 2).fields, now: 0)
        link.connection(true, now: 100)
        XCTAssertEqual(link.receive(FakeTransport.hello, now: 200).isHello, true)
        XCTAssertEqual(transport.types(), ["state", "hello", "state", "state"],
                       "sent into nothing, then the ask and the state on connect, then the state for the hello")
        XCTAssertEqual(transport.sent.last, sampleSnapshot(busy: 2).jsonLine)
        XCTAssertEqual(link.hello.map(DeviceInfo.init)?.id, "b00p-54fe")
        XCTAssertNotNil(link.do("react", args: Moment(say: .done).args, now: 300) { _ in })

        link.receive(#"{"t":"hello","app":"boop","id":"b00p-7f3a","fw":"0.3.1","does":["react"]}"#, now: 400)
        XCTAssertEqual(link.trouble, .tooOld)
        XCTAssertEqual(link.trouble?.description, "the device's firmware is too old for this app: flash it")
        XCTAssertNil(link.hello)
        var outcome: DeviceLink.Outcome?
        XCTAssertNil(link.do("react", now: 500) { outcome = $0 })
        XCTAssertEqual(outcome, .failed(.incompatible))
        XCTAssertEqual(transport.types().last, "state", "it still gets the state")
        link.connection(false, now: 600)
        XCTAssertNil(link.trouble)
    }

    /// The fake device's `hello.does` is the firmware's
    /// (`kDoNames` in firmware/src/app/device.cpp, in its order), and the
    /// names the Mac sends are those, no more and no fewer: LinkKit fails a
    /// `do` whose name the `hello` doesn't list, so a name the firmware drops
    /// or renames would silently cost Boop that reaction, or every reaction;
    /// and a name only the firmware has is one nothing plays, as `starting`
    /// was.
    func testTheMacSendsOnlyNamesTheFirmwarePlays() throws {
        let device = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../../firmware/src/app/device.cpp").standardizedFileURL
        let source = try String(contentsOf: device, encoding: .utf8)
        let from = try XCTUnwrap(source.range(of: "kDoNames[kDoCount] = {"))
        let to = try XCTUnwrap(source.range(of: "};", range: from.upperBound..<source.endIndex))
        let re = try NSRegularExpression(pattern: #""([a-z_]+)""#)
        let body = String(source[from.upperBound..<to.lowerBound])
        let firmware = re.matches(in: body, range: NSRange(body.startIndex..., in: body))
            .map { String(body[Range($0.range(at: 1), in: body)!]) }
        let hello = try XCTUnwrap({ if case .hello(let h) = Wire.decode(FakeTransport.hello) { h } else { nil } }())
        XCTAssertEqual(hello.does, firmware, "the fake device plays what the firmware does")
        // The animations the Mac asks the device to play, each its design
        // state's name, besides `listening`, which only push-to-talk plays.
        // A tap's `poked` and `tap_spam` the device plays itself.
        let anims = ["task_complete", "reply_ready", "wake_up", "notice"]
        let sent = anims + [Moment.react, BoopDevice.listening, BoopDevice.stopListening, WorkStream.action]
        XCTAssertEqual(Set(sent).subtracting(firmware), [], "every name the Mac sends is one the firmware plays")
        XCTAssertEqual(Set(firmware).subtracting(sent), [], "and the firmware lists none the Mac never sends")
    }

    /// Bluetooth off, refused or missing is said in plain words, with what
    /// to do, in Boop's name. Only the words: nothing here may start
    /// Bluetooth (CLAUDE.md).
    func testBluetoothThatCantBeUsedSaysWhy() {
        XCTAssertEqual(BLETransport.trouble(.poweredOff, appName: "Boop")?.words, "Bluetooth is off. Turn it on in Control Center.")
        XCTAssertEqual(BLETransport.trouble(.unauthorized, appName: "Boop")?.words,
                       "Boop isn't allowed to use Bluetooth. Allow it in System Settings → Privacy & Security → Bluetooth.")
        for state in [CBManagerState.poweredOn, .resetting, .unknown] { XCTAssertNil(BLETransport.trouble(state, appName: "Boop")) }
    }

    /// A card with no pack, or another pack than the app's,
    /// leaves Boop without its voice, and the log says so once for each
    /// hello that changes.
    func testACardWithoutTheAppsPackHasNoVoice() {
        let lines = Lines()
        let transport = FakeTransport()
        let link = BoopDevice.link(transport)
        link.onHello = { DeviceInfo($0).logLines.forEach(lines.add) }
        link.connection(true, now: 0)
        func hello(_ voice: String?) -> String {
            FakeTransport.hello.replacingOccurrences(of: #","voice":"\#(Recording.voiceVersion)""#, with: voice.map { #","voice":"\#($0)""# } ?? "")
        }
        link.receive(hello("none"), now: 100)
        link.receive(hello("none"), now: 200)
        XCTAssertEqual(link.hello.map(DeviceInfo.init)?.hasTheVoice, false)
        XCTAssertEqual(lines.all.filter { $0.contains("Boop says nothing until they match") }.count, 1)
        XCTAssertEqual(lines.all.first, "device: b00p-54fe firmware 1.0.0 voice none")
        link.receive(hello("0123456789abcdef"), now: 300)
        XCTAssertEqual(link.hello.map(DeviceInfo.init)?.hasTheVoice, false)
        link.receive(hello(Recording.voiceVersion), now: 400)
        XCTAssertEqual(link.hello.map(DeviceInfo.init)?.hasTheVoice, true)
        link.receive(hello(nil), now: 500)
        XCTAssertEqual(link.hello.map(DeviceInfo.init)?.hasTheVoice, true, "firmware that doesn't say")
    }

    /// characters/CHARACTER.md §10: a board built with another character
    /// pack, or another version of it, says so in its hello, and the log
    /// says so. Firmware that doesn't say counts as the app's.
    func testABoardWithAnotherPackSaysSo() {
        let lines = Lines()
        let link = BoopDevice.link(FakeTransport())
        link.onHello = { DeviceInfo($0).logLines.forEach(lines.add) }
        link.connection(true, now: 0)
        func hello(_ pack: String?, _ version: String = CharacterPack.active.version) -> String {
            String(FakeTransport.hello.dropLast()) + (pack.map { #","pack":"\#($0) \#(version)"}"# } ?? "}")
        }
        link.receive(hello(CharacterPack.active.id), now: 100)
        XCTAssertEqual(link.hello.map(DeviceInfo.init)?.hasThePack, true)
        XCTAssertEqual(link.hello.map(DeviceInfo.init)?.pack, DeviceInfo.appPack)
        link.receive(hello("other"), now: 200)
        XCTAssertEqual(link.hello.map(DeviceInfo.init)?.hasThePack, false)
        XCTAssertTrue(lines.all.contains("device: its firmware is built with the other \(CharacterPack.active.version) character pack, "
                                         + "the app runs \(DeviceInfo.appPack): some of its faces won't match the app's moods"), "\(lines.all)")
        XCTAssertEqual(link.hello.map(DeviceInfo.init)?.hasTheCharacter, false)
        link.receive(hello(CharacterPack.active.id, "9.9.9"), now: 300)
        XCTAssertEqual(link.hello.map(DeviceInfo.init)?.hasThePack, false, "another version")
        XCTAssertEqual(link.hello.map(DeviceInfo.init)?.hasTheCharacter, true, "the same character, another version")
        link.receive(hello(nil), now: 400)
        XCTAssertEqual(link.hello.map(DeviceInfo.init)?.hasThePack, true, "firmware that doesn't say")
    }

    /// The widest name the Mac sends: 47 bytes that JSON escapes to two
    /// each. Control characters, six bytes escaped, clip turns to spaces.
    private let widest = BoardState.clip(String(repeating: "\"", count: 60), max: BoardState.maxSignBytes)
    private let esc = String(repeating: #"\""#, count: 47)

    /// The most calendar tags that can be on at once: a part of the day,
    /// a Friday the 13th that's also a holiday, Programmers' Day, Lunar
    /// New Year and a party. The board gets those it reads.
    private let mostTags = ["morning", "friday", "friday13", "aprilfools", "programmers", "lunar", "party"]

    /// A line is at most 512 bytes. The biggest `state`,
    /// with a 47-byte project and name that escape to two bytes a
    /// character, the counts at their widest and the most tags, fits.
    func testEveryStateLineFitsTheProtocol() {
        XCTAssertEqual(BoardState.clip("a\u{1}b\u{7F}c\td"), "a b c d")
        // What draws nothing goes, rather than a "?" each on the board.
        XCTAssertEqual(BoardState.clip("odd\u{200B}-status\u{202E}", marked: true), "odd-status")
        // A name the board would show as mostly "?" gives way to its project.
        XCTAssertEqual(BoardState.boardName("Fix the nav"), "Fix the nav")
        XCTAssertEqual(BoardState.boardName("Fix 🐛 in the nav"), "Fix 🐛 in the nav", "an emoji is left out, the rest drawn")
        XCTAssertEqual(BoardState.boardName("日本語のバグ"), "日本語のバグ")
        XCTAssertNil(BoardState.boardName("δοκιμή"), "unsupported script falls back to the project")
        XCTAssertNil(BoardState.boardName("🐛🔥✨"), "nothing left")
        XCTAssertEqual(BoardState.boardName("Ünïcödé café"), "Ünïcödé café")
        let s = BoardState(doing: "working", mood: "determined",
                              attn: .init(agent: "claude", project: widest, name: widest, more: 999, id: Int(Int32.max), kind: .question),
                              working: 999, idle: 999, helpers: 999, vol: 10, when: mostTags)
        XCTAssertLessThanOrEqual(s.jsonLine.utf8.count, Wire.maxLine)
        XCTAssertNotNil(try? JSONSerialization.jsonObject(with: Data(s.jsonLine.utf8)))
        XCTAssertEqual(s.jsonLine, #"{"t":"state","base":"working","mood":"determined","attn":{"agent":"claude","project":"\#(esc)","name":"\#(esc)","more":999,"id":2147483647,"kind":"question"},"busy":999,"idle":999,"helpers":999,"vol":10,"when":["morning","friday","programmers","lunar","party"]}"#)
        XCTAssertEqual(s.jsonLine, Wire.state(s.fields), "LinkKit's state, Boop's fields")
    }

    /// The tier reached, your hands and the Mac's side are tags too;
    /// and the to-do count goes only with nothing needing you. The widest line
    /// either way, with every tag that can be on at once, fits.
    func testTheTiersAndToDoCountFitTheLine() {
        let every = mostTags + ["tier3", "reading", "macright"]
        var needs = BoardState(doing: "working", mood: "determined",
                                  attn: .init(agent: "claude", project: widest, name: widest, more: 999, id: Int(Int32.max)),
                                  working: 999, idle: 999, helpers: 999, vol: 10, when: every)
        XCTAssertFalse(needs.jsonLine.contains(#""xp""#), "the board has no bar: a state carries no XP")
        XCTAssertLessThanOrEqual(needs.jsonLine.utf8.count, Wire.maxLine)
        var todo = BoardState(doing: "working", activity: "analyzing", mood: "determined", attn: nil, working: 999, idle: 999, helpers: 999,
                                 vol: 10, when: every, todo: .init(done: Int(Int32.max), total: Int(Int32.max)))
        XCTAssertLessThanOrEqual(todo.jsonLine.utf8.count, Wire.maxLine)
        XCTAssertTrue(todo.jsonLine.hasSuffix(#""todo":{"done":2147483647,"total":2147483647}}"#), todo.jsonLine)
    }

    /// `act` goes after `base`; the widest line that can
    /// carry it, with the longest names escaped, still fits in 512 bytes.
    func testTheActivityFitsTheLine() {
        let working = BoardState(doing: "working", activity: "analyzing", mood: "happy", attn: nil, working: 2, vol: 6)
        XCTAssertEqual(working.jsonLine, #"{"t":"state","base":"working","act":"analyzing","mood":"happy","busy":2,"vol":6}"#, "no idle, helpers or tags: none sent")
        XCTAssertEqual(working.visual, "analyzing")
        XCTAssertEqual(working.look, "analyzing")
        let s = BoardState(doing: "working", activity: "analyzing", mood: "determined",
                              attn: .init(agent: "claude", project: widest, name: widest, more: 999, id: Int(Int32.max)),
                              working: 999, idle: 999, helpers: 999, vol: 10, when: mostTags)
        XCTAssertLessThanOrEqual(s.jsonLine.utf8.count, Wire.maxLine)
        XCTAssertEqual(s.visual, "needs_you", "needs you wins")
        XCTAssertLessThanOrEqual(Act.allCases.map(\.rawValue.utf8.count).max()!, "delegating".utf8.count)
    }

    /// The simulator, Boop's body on the screen (`DeviceChooser`): chosen, its
    /// link is made then and started, the board's let go and its lines no
    /// longer heard; chosen back, the board is Boop's body again. Whoever
    /// shows the choice hears both changes.
    func testTheSimulatorIsMadeWhenChosenAndTheBoardComesBack() {
        let board = FakeTransport(), made = Lines(), choices = Lines(), lines = Lines(), ups = Lines()
        let window = FakeTransport()
        window.name = "simulator"
        let chooser = DeviceChooser(board: board, simulator: { made.add("made"); return window })
        chooser.onChoice { choices.add($0.rawValue) }
        chooser.start(onLine: { lines.add($0) }, onConnection: { ups.add($0 ? "up" : "down") })
        XCTAssertEqual(chooser.choice, .board)
        XCTAssertNotNil(board.onLine, "on the board until it's chosen")
        XCTAssertEqual(made.all, [], "made only when it's chosen")
        board.onConnection?(true)
        board.onLine?("from the board")
        chooser.choose(.simulator)
        XCTAssertEqual(made.all, ["made"])
        XCTAssertEqual(chooser.choice, .simulator)
        XCTAssertEqual(chooser.name, "simulator")
        XCTAssertNotNil(window.onLine, "the window's link is started")
        window.onConnection?(true)
        board.onLine?("from the board, late")
        window.onLine?("from the window")
        XCTAssertEqual(lines.all, ["from the board", "from the window"], "the window's line, and not the board's")
        XCTAssertEqual(ups.all, ["up", "down", "up"], "the board's link dropped, then the window's came up")
        chooser.send("to the window")
        XCTAssertTrue(window.lines.contains("to the window"))
        XCTAssertFalse(board.lines.contains("to the window"))
        chooser.choose(.board)
        XCTAssertEqual(chooser.choice, .board)
        XCTAssertEqual(choices.all, ["simulator", "board"])
        chooser.send("to the board")
        XCTAssertTrue(board.lines.contains("to the board"))
        chooser.stop()
    }

    /// Chosen before it starts (the app kept the simulator as Boop's
    /// body): the board is never started, so Bluetooth is never used.
    func testTheSimulatorChosenBeforeTheStartLeavesTheBoardAlone() {
        let board = FakeTransport(), window = FakeTransport()
        let chooser = DeviceChooser(board: board, simulator: { window })
        chooser.choose(.simulator)
        chooser.start(onLine: { _ in }, onConnection: { _ in })
        XCTAssertNil(board.onLine, "the board is never started")
        XCTAssertNotNil(window.onLine)
        chooser.stop()
    }

    /// The chooser passes on how much waits on the transport it chose:
    /// with none, a stream is never paced and Bluetooth gives the link up.
    func testTheChooserPassesOnTheBacklog() {
        let board = FakeTransport(), window = FakeTransport()
        board.waiting = 900
        let chooser = DeviceChooser(board: board, simulator: { window })
        XCTAssertEqual(chooser.backlog, 900)
        chooser.choose(.simulator)
        XCTAssertEqual(chooser.backlog, 0)
    }

    /// The board you chose speaks alone: gone, nothing takes its place,
    /// until you let go of it, and then the Mac does.
    func testTheBoardYouChoseIsNeverStoodInFor() {
        let board = FakeTransport(), mac = FakeTransport(), made = Lines(), lines = Lines(), ups = Lines()
        mac.name = DeviceChooser.macName
        let chooser = DeviceChooser(board: board, simulator: { FakeTransport() }, mac: { made.add("mac"); return mac }, selected: true)
        chooser.start(onLine: { lines.add($0) }, onConnection: { ups.add($0 ? "up" : "down") })
        board.onConnection?(true)
        board.onConnection?(false)
        XCTAssertEqual(made.all, [], "it's quiet until the board is back")
        XCTAssertEqual(ups.all, ["up", "down"])
        chooser.selectBoard(false)
        mac.onConnection?(true)
        XCTAssertEqual(chooser.name, DeviceChooser.macName)
        chooser.send("to the Mac")
        XCTAssertTrue(mac.lines.contains("to the Mac"))
        XCTAssertFalse(board.lines.contains("to the Mac"))
        // Chosen again, it's the only one, here or not.
        chooser.selectBoard(true)
        XCTAssertEqual(ups.all, ["up", "down", "up", "down"])
        XCTAssertEqual(made.all, ["mac"])
        chooser.stop()
    }

    /// With no board chosen yet the Mac is the body at once, and a board
    /// that turns up takes over, one body at a time.
    func testTheMacIsTheBodyUntilABoardTurnsUp() {
        let board = FakeTransport(), mac = FakeTransport(), made = Lines(), lines = Lines(), ups = Lines()
        mac.name = DeviceChooser.macName
        let chooser = DeviceChooser(board: board, simulator: { FakeTransport() }, mac: { made.add("mac"); return mac }, selected: false)
        chooser.start(onLine: { lines.add($0) }, onConnection: { ups.add($0 ? "up" : "down") })
        let fromMac = mac.onLine
        mac.onConnection?(true)
        mac.onLine?("from the Mac")
        board.onConnection?(true)
        XCTAssertEqual(ups.all, ["up", "down", "up"], "the Mac's went, then the board's came")
        fromMac?("from the Mac, late")
        chooser.send("to the board")
        XCTAssertTrue(board.lines.contains("to the board"))
        XCTAssertEqual(lines.all.filter { !$0.contains("hello") }, ["from the Mac"])
        chooser.selectBoard(true)  // its first tap pairs it
        board.onConnection?(false)
        XCTAssertEqual(made.all, ["mac"])
        chooser.stop()
    }

    /// The simulator, chosen, takes over at once, and put away it's silent
    /// as a board is; back to no board, the Mac is the body again.
    func testTheSimulatorIsTheOnlyBodyOnceChosen() {
        let macs = [FakeTransport(), FakeTransport()], window = FakeTransport(), made = Lines(), ups = Lines()
        macs.forEach { $0.name = DeviceChooser.macName }
        window.name = "simulator"
        let chooser = DeviceChooser(board: nil, simulator: { window }, mac: { made.add("mac"); return macs[made.all.count - 1] })
        XCTAssertEqual(chooser.name, "none")
        chooser.start(onLine: { _ in }, onConnection: { ups.add($0 ? "up" : "down") })
        macs[0].onConnection?(true)
        chooser.choose(.simulator)
        XCTAssertEqual(chooser.name, "simulator")
        window.onConnection?(true)
        window.onConnection?(false)
        XCTAssertEqual(made.all, ["mac"], "its window put away, nothing speaks for it")
        chooser.choose(.board)
        macs[1].onConnection?(true)
        XCTAssertEqual(ups.all, ["up", "down", "up", "down", "up"])
        chooser.stop()
    }

    func testLinkSettings() {
        XCTAssertEqual(LinkSetting("usb:/tmp/x.sock"), .usb("/tmp/x.sock"))
        XCTAssertEqual(LinkSetting("ble"), .bluetooth)
        XCTAssertEqual(LinkSetting("none"), LinkSetting.none)
        XCTAssertNil(LinkSetting("usb:"))
        XCTAssertNil(LinkSetting("wifi"))
    }
}

extension Wire.Message {
    var isHello: Bool {
        if case .hello = self { return true }
        return false
    }
}
