import Foundation
import MellowHarness
import XCTest
@testable import BoopDevKit
@testable import BoopKit

/// What Boop notices of you at the Mac (`Along`, `Anchor`): each rule's
/// times and thresholds, and that its facts reach the board as tags and
/// `ptr` and nothing else.
final class AlongTests: XCTestCase, HeadlessRig {
    /// A reading every quarter second from `from` to `to`, `each` making it.
    @discardableResult
    func run(_ along: inout Along, from: Int64, to: Int64, anchor: Anchor? = nil,
             _ each: (Int64) -> Along.Facts) -> Along.Now {
        var now = Along.Now()
        var t = from
        while t <= to {
            now = along.read(each(t), anchor: anchor, at: t)
            t += Along.slotMs
        }
        return now
    }

    func reading(key: Int64? = 60_000, idle: Int64 = 0) -> Along.Facts {
        var r = Along.Facts()
        r.keyIdleMs = key
        r.idleMs = idle
        return r
    }

    let display = Anchor.Rect(x: 0, y: 0, width: 1500, height: 1000)

    /// Pins the side rule: an anchor in its display's left third puts the
    /// Mac on Boop's right (`macright`), in its right third on its left, in
    /// the middle third up (`macup`: Boop sits under the screen).
    func testTheSideComesFromWhereTheAnchorSits() {
        XCTAssertEqual(Anchor.sideThird, 1.0 / 3)
        XCTAssertEqual(Anchor(x: 0, y: 500, display: display).side, .right)
        XCTAssertEqual(Anchor(x: 499, y: 990, display: display).side, .right)
        XCTAssertEqual(Anchor(x: 501, y: 990, display: display).side, .up, "under the screen's middle")
        XCTAssertEqual(Anchor(x: 999, y: 0, display: display).side, .up)
        XCTAssertEqual(Anchor(x: 1001, y: 990, display: display).side, .left)
        XCTAssertEqual(Anchor(x: 1500, y: 500, display: display).side, .left)
        // On a second display to the right of the first, by its own width.
        let second = Anchor.Rect(x: 1500, y: 0, width: 2000, height: 1200)
        XCTAssertEqual(Anchor(x: 1600, y: 600, display: second).side, .right)
        XCTAssertEqual(Anchor(x: 3400, y: 600, display: second).side, .left)
        XCTAssertEqual(Anchor.Side.left.tag, "macleft")
        XCTAssertEqual(Anchor.Side.right.tag, "macright")
        XCTAssertEqual(Anchor.Side.up.tag, "macup")
    }

    /// Pins the pointer's maths: the way from Boop (`standOffPt` out past
    /// the edge nearest its anchor) to the pointer, as you see the board:
    /// left is left, up is up (y down on the wire), its size growing with
    /// the distance, half way out at `kneePt`, and never past
    /// `Pointer.reach`; `near` within `nearPt` of the anchor.
    func testThePointerIsTheWayFromBoopToIt() {
        XCTAssertEqual([Anchor.standOffPt, Anchor.nearPt, Anchor.kneePt], [120, 100, 400])
        XCTAssertEqual(Pointer.reach, 10)
        // Boop on the screen's left, half way down: it stands at (-120, 500).
        let anchor = Anchor(x: 0, y: 500, display: display)
        let right = anchor.pointer(at: 1400, 500)
        XCTAssertTrue(right.x > 7 && right.y == 0 && !right.near, "\(right)")
        let up = anchor.pointer(at: -120, 0)
        XCTAssertTrue(up.x == 0 && up.y < -4, "above Boop is up: \(up)")
        let down = anchor.pointer(at: -120, 1000)
        XCTAssertTrue(down.y > 4, "\(down)")
        // At the anchor: into the screen, a little, and near.
        let at = anchor.pointer(at: 0, 500)
        XCTAssertTrue(at.near && at.x > 0 && at.x <= 3 && at.y == 0, "\(at)")
        XCTAssertFalse(anchor.pointer(at: 101, 500).near)
        // Half way out at the knee, more further, never past the reach.
        XCTAssertEqual(anchor.pointer(at: 400 - 120, 500).x, 5)
        let far = anchor.pointer(at: 100_000, -100_000)
        XCTAssertTrue(abs(far.x) <= 10 && abs(far.y) <= 10 && far.x > 6 && far.y < -6, "\(far)")
        // Boop on the right, under the screen's bottom edge: to its left is left.
        let rightSide = Anchor(x: 1400, y: 1000, display: display)
        XCTAssertTrue(rightSide.pointer(at: 200, 1100).x < -5)
        XCTAssertTrue(rightSide.pointer(at: 1400, 100).y < -5, "up the screen")
    }

    /// Boop's body on the screen (the simulator in its window) looks from
    /// where it is, not from out past the screen's edge as a board on the
    /// desk does: the pointer's way is from the body itself, near is near
    /// it, and the side is the rest of the screen's. Where a window is
    /// isn't kept as where the board sits.
    func testABodyOnTheScreenLooksFromWhereItIs() throws {
        let body = Anchor(x: 1400, y: 900, display: display, onScreen: true)
        XCTAssertEqual(body.side, .left, "by the screen's right edge: the screen is on its left")
        let left = body.pointer(at: 200, 900)
        XCTAssertTrue(left.x < -7 && left.y == 0, "\(left)")
        let up = body.pointer(at: 1400, 100)
        XCTAssertTrue(up.x == 0 && up.y < -6, "straight above it: \(up)")
        XCTAssertTrue(body.pointer(at: 1450, 950).near && !body.pointer(at: 1250, 900).near)
        XCTAssertEqual(body.pointer(at: 1400, 900), Pointer(x: 0, y: 0, near: true), "on it")
        // A board shown there looks from the desk, past the screen's edge.
        let board = Anchor(x: 1400, y: 900, display: display)
        XCTAssertTrue(board.pointer(at: 1400, 100).x < 0, "the desk is right of the screen")
        let kept = try JSONEncoder().encode(body)
        XCTAssertFalse(String(decoding: kept, as: UTF8.self).contains("onScreen"))
        let read = try JSONDecoder().decode(Anchor.self, from: kept)
        XCTAssertEqual(read, board, "kept, it would be a board's place")
    }

    /// Pins typing fast: keys in at least 6 of the last 8 quarter seconds,
    /// read every quarter second, and only while typing at all; once fast,
    /// fast until keys come in 3 of them or fewer, or 1 s below 6, so a
    /// flicker at the edge isn't one.
    func testTypingFastIsKeysInMostQuarterSeconds() {
        XCTAssertEqual([Along.slotMs, Int64(Along.windowSlots), Int64(Along.fastSlots), Int64(Along.slowSlots), Along.slowMs],
                       [250, 8, 6, 3, 1000])
        // A key every quarter second: fast once six are in.
        var along = Along()
        var now = run(&along, from: t0, to: t0 + 4 * 250) { _ in self.reading(key: 10) }
        XCTAssertFalse(now.fast, "five quarter seconds in")
        now = along.read(reading(key: 10), anchor: nil, at: t0 + 5 * 250)
        XCTAssertTrue(now.fast && now.hands == .typing)
        XCTAssertEqual(now.tags, ["typing", "typingfast"])
        // Every other quarter second: typing, not fast.
        var slow = Along()
        let sometimes = run(&slow, from: t0, to: t0 + 4000) { t in self.reading(key: (t - t0) / 250 % 2 == 0 ? 10 : 260) }
        XCTAssertTrue(sometimes.hands == .typing && !sometimes.fast)
        // Fast, then every other quarter second: still fast a while (a
        // flicker at the edge), and not once it's been a second below six.
        var edge = Along()
        run(&edge, from: t0, to: t0 + 3000) { _ in self.reading(key: 10) }
        let half = { (t: Int64) in self.reading(key: (t - t0) / 250 % 2 == 0 ? 260 : 10) }
        XCTAssertTrue(run(&edge, from: t0 + 3250, to: t0 + 4500, half).fast, "four or five of eight: still fast")
        XCTAssertFalse(run(&edge, from: t0 + 4750, to: t0 + 5500, half).fast, "three of eight, or a second below six")
        // Five of eight for a second: not fast any more.
        var five = Along()
        run(&five, from: t0, to: t0 + 3000) { _ in self.reading(key: 10) }
        let twoOfThree = { (t: Int64) in self.reading(key: (t - t0) / 250 % 3 == 0 ? 260 : 10) }
        XCTAssertTrue(run(&five, from: t0 + 3250, to: t0 + 3750, twoOfThree).fast)
        XCTAssertFalse(run(&five, from: t0 + 4000, to: t0 + 6000, twoOfThree).fast, "a second below six")
        // Fast, then a stop: not fast once three or fewer are left.
        var stops = Along()
        run(&stops, from: t0, to: t0 + 3000) { _ in self.reading(key: 10) }
        let paused = run(&stops, from: t0 + 3250, to: t0 + 4250) { t in self.reading(key: t - (t0 + 3000)) }
        XCTAssertTrue(paused.hands == .typing && !paused.fast)
    }

    func sounding(_ on: Bool) -> (Int64) -> Along.Facts {
        { _ in
            var f = self.reading()
            f.sound = on
            return f
        }
    }

    /// Pins music: any sound, whatever plays it (a music app, a browser in
    /// front or not, a video), on once it has played 45 s with no scroll, so
    /// never the seconds an app's output keeps running after an effect, nor
    /// a feed's muted videos as you scroll by them; off once it
    /// has been off 8 s, so a gap between tracks or videos doesn't end it;
    /// none on a call.
    func testMusicIsAnySoundThatGoesOn() {
        XCTAssertEqual([Along.soundOnMs, Along.soundOffMs], [45_000, 8000])
        // Effects, each running the output 4 s, a second or two apart, for a minute: never music.
        var effects = Along()
        let bursts = { (t: Int64) in self.sounding((t - t0) % 6000 < 4000)(t) }
        for t in stride(from: t0, through: t0 + 60_000, by: 250) {
            XCTAssertFalse(effects.read(bursts(t), anchor: nil, at: t).music, "effects aren't music")
        }
        var along = Along()
        XCTAssertFalse(run(&along, from: t0, to: t0 + 44_750, sounding(true)).music, "a short sound isn't music")
        XCTAssertEqual(along.read(sounding(true)(0), anchor: nil, at: t0 + 45_000).tags, ["reading", "music"])
        // An hour of it: music the whole time.
        for t in stride(from: t0 + 45_000, through: t0 + 3_600_000, by: 250) {
            XCTAssertTrue(along.read(sounding(true)(t), anchor: nil, at: t).music)
        }
        // A gap of 7 s (the next video loading): still on; 8 s off: gone.
        let back = t0 + 3_600_000
        XCTAssertTrue(run(&along, from: back + 250, to: back + 7250, sounding(false)).music)
        XCTAssertTrue(run(&along, from: back + 7500, to: back + 9000, sounding(true)).music, "back before 8 s")
        XCTAssertTrue(run(&along, from: back + 9250, to: back + 17_000, sounding(false)).music)
        XCTAssertFalse(run(&along, from: back + 17_250, to: back + 17_500, sounding(false)).music)
        // Sound that starts while you scroll is the feed's: none for as
        // long as you scroll, and the wait starts once you stop. Music
        // already on plays on through a scroll.
        var feed = Along()
        let scrolls = { (t: Int64) -> Along.Facts in var f = self.sounding(true)(t); f.keyIdleMs = 60_000; f.scrollIdleMs = 0; return f }
        XCTAssertFalse(run(&feed, from: t0, to: t0 + 300_000, scrolls).music, "a feed isn't music")
        XCTAssertFalse(run(&feed, from: t0 + 300_250, to: t0 + 344_000, sounding(true)).music)
        XCTAssertTrue(run(&feed, from: t0 + 344_250, to: t0 + 346_000, sounding(true)).music)
        XCTAssertTrue(run(&feed, from: t0 + 346_250, to: t0 + 400_000, scrolls).music, "music plays on through a scroll")
        // On a call, none.
        var onCall = Along()
        let call = run(&onCall, from: t0, to: t0 + 45_000) { _ in var r = self.reading(); r.sound = true; r.camera = true; return r }
        XCTAssertTrue(call.onCall && !call.music)
        XCTAssertEqual(call.tags, ["reading", "oncall"])
    }

    /// Pins the Mac's line while music plays, in the name the person gave
    /// Boop: the popover's and the menu bar's.
    func testTheMacSaysItLikesYourMusic() {
        XCTAssertEqual(Narration.music, "Likes your music")
        var snapshot = BoardState(doing: "idle", mood: "calm", attn: nil, working: 0, vol: 0)
        XCTAssertFalse(snapshot.music)
        snapshot.when = ["day", "music"]
        XCTAssertTrue(snapshot.music)
    }

    /// Pins the way you scroll: while scrolling, `scrolldown` or `scrollup`
    /// by the last scroll's sign, none when the Mac doesn't know it, and
    /// none once you stop.
    func testTheWayYouScroll() {
        func scrolling(idle: Int64 = 0, down: Bool?) -> (Int64) -> Along.Facts {
            { _ in var r = self.reading(); r.scrollIdleMs = idle; r.scrollDown = down; return r }
        }
        var along = Along()
        XCTAssertEqual(run(&along, from: t0, to: t0 + 500, scrolling(down: true)).tags, ["scrolling", "scrolldown"])
        XCTAssertEqual(run(&along, from: t0 + 750, to: t0 + 1000, scrolling(down: false)).tags, ["scrolling", "scrollup"])
        XCTAssertEqual(run(&along, from: t0 + 1250, to: t0 + 1500, scrolling(down: nil)).tags, ["scrolling"], "the way not known")
        XCTAssertEqual(run(&along, from: t0 + 1750, to: t0 + 2000, scrolling(idle: 60_000, down: true)).tags, ["reading"], "stopped")
    }

    /// Pins the way a scroll goes as your fingers': with natural scrolling
    /// the page goes with them, so Boop looks the way the page moves; with
    /// it off the page goes against them, so Boop looks the other way.
    func testAScrollsWayIsYourFingers() {
        XCTAssertEqual(Along.scrollDown(deltaY: -3, natural: true), false, "natural: fingers up, the page moves up")
        XCTAssertEqual(Along.scrollDown(deltaY: 3, natural: true), true, "natural: fingers down, the page moves down")
        XCTAssertEqual(Along.scrollDown(deltaY: -3, natural: false), true, "not natural: wheel down, the page moves up")
        XCTAssertEqual(Along.scrollDown(deltaY: 3, natural: false), false, "not natural: wheel up, the page moves down")
        XCTAssertNil(Along.scrollDown(deltaY: 0, natural: true), "a sideways scroll has no way")
    }

    /// Pins the call: a camera on for 5 s; off once it has been off 5 s.
    /// Another app recording with no camera isn't a call: it's you
    /// speaking (dictation, a voice prompt), on after 0.6 s and off 1.5 s
    /// after it stops; with a camera too, it's the call's.
    func testACallIsTheCameraAndSpeakingIsAnotherAppsMic() {
        XCTAssertEqual([Along.callOnMs, Along.callOffMs], [5000, 5000])
        XCTAssertEqual([Along.speakOnMs, Along.speakOffMs], [600, 1500])
        func with(camera: Bool = false, mic: Bool = false) -> (Int64) -> Along.Facts {
            { _ in var r = self.reading(); r.camera = camera; r.otherInput = mic; return r }
        }
        var camera = Along()
        XCTAssertFalse(run(&camera, from: t0, to: t0 + 4750, with(camera: true)).onCall)
        XCTAssertTrue(run(&camera, from: t0 + 5000, to: t0 + 5000, with(camera: true)).onCall)
        XCTAssertTrue(run(&camera, from: t0 + 5250, to: t0 + 9750, with()).onCall, "a moment off isn't the end")
        XCTAssertFalse(run(&camera, from: t0 + 10_000, to: t0 + 10_250, with()).onCall)
        var mic = Along()
        XCTAssertFalse(run(&mic, from: t0, to: t0 + 500, with(mic: true)).speaking)
        let speaking = run(&mic, from: t0 + 750, to: t0 + 6000, with(mic: true))
        XCTAssertTrue(speaking.speaking && !speaking.onCall, "speaking, not a call")
        XCTAssertTrue(speaking.tags.contains("speaking") && !speaking.tags.contains("oncall"))
        XCTAssertTrue(run(&mic, from: t0 + 6250, to: t0 + 7250, with()).speaking, "a pause isn't the end")
        XCTAssertFalse(run(&mic, from: t0 + 7500, to: t0 + 7750, with()).speaking)
        var both = Along()
        let call = run(&both, from: t0, to: t0 + 6000, with(camera: true, mic: true))
        XCTAssertTrue(call.onCall && !call.speaking, "a camera too: the call's")
    }

    /// Pins the pointer's following: only with an anchor, only once it
    /// moves (2 points or more), and none 3 s after it stopped.
    func testThePointerIsFollowedWhileItMoves() {
        XCTAssertEqual(Along.pointerStillMs, 3000)
        let anchor = Anchor(x: 0, y: 500, display: display)
        func at(_ x: Double, _ y: Double) -> Along.Facts {
            var r = reading()
            r.pointerX = x
            r.pointerY = y
            return r
        }
        var along = Along()
        XCTAssertNil(along.read(at(700, 500), anchor: anchor, at: t0).pointer, "not moved yet")
        XCTAssertNil(along.read(at(701, 500), anchor: anchor, at: t0 + 250).pointer, "a point isn't a move")
        XCTAssertNotNil(along.read(at(800, 500), anchor: anchor, at: t0 + 500).pointer)
        XCTAssertNotNil(along.read(at(800, 500), anchor: anchor, at: t0 + 3250).pointer)
        XCTAssertNil(along.read(at(800, 500), anchor: anchor, at: t0 + 3500).pointer, "still 3 s")
        var none = Along()
        run(&none, from: t0, to: t0 + 1000) { t in at(Double(t - t0), 500) }
        XCTAssertNil(none.read(at(2000, 500), anchor: nil, at: t0 + 1250).pointer, "no anchor: no following")
    }

    // MARK: The runtime

    var dir: URL!

    override func setUpWithError() throws { try makeDir("along") }
    override func tearDownWithError() throws { removeDir() }

    /// Where the body on the screen is now, as its window says it.
    final class Place: @unchecked Sendable {
        private let lock = NSLock()
        private var kept: Anchor?
        var now: Anchor? {
            get { lock.withLock { kept } }
            set { lock.withLock { kept = newValue } }
        }
    }

    /// Boop's body on the screen says where it is as it's moved
    /// (`Runtime.Options.onScreen`): Boop sits there, whatever place its
    /// board was shown, the pointer is followed from the body itself, and
    /// the side follows the body at the next reading of your hands, not
    /// held back as a move of the pointer is. Put away, Boop sits where
    /// its board was shown again; that place is never changed.
    func testABodyOnTheScreenIsWhereBoopSits() throws {
        let clock = VirtualClock(t0)
        let place = Place()
        let runtime = try makeRuntime(clock: clock, onScreen: { place.now })
        func snapshot() -> BoardState { runtime.home.sync { runtime.core.snapshot(at: clock.now) } }
        func sides() -> [String] { snapshot().when.filter { $0.hasPrefix("mac") } }
        dev(runtime, #"{"dev":"presence","idle_ms":0,"key_idle_ms":60000}"#)
        dev(runtime, #"{"dev":"along","pointer":[700,500],"display":[0,0,1500,1000]}"#)
        dev(runtime, #"{"dev":"anchor","at":[0,500]}"#)
        runtime.home.sync {}
        XCTAssertEqual(sides(), ["macright"], "its board, shown left of the screen")
        let board = try XCTUnwrap(AppSettings.load(from: dir).anchor)

        place.now = Anchor(x: 1400, y: 900, display: display, onScreen: true)
        dev(runtime, #"{"dev":"along","pointer":[1400,300]}"#)
        XCTAssertEqual(sides(), ["macleft"], "on the screen, by its right edge")
        let up = try XCTUnwrap(snapshot().pointer)
        XCTAssertTrue(up.x == 0 && up.y < -5, "straight above the body: \(up)")
        XCTAssertNotNil(runtime.home.sync { runtime.latest?.pointer }, "sent")

        // Moved across the screen, the pointer where it was: a `state` at once.
        place.now = Anchor(x: 100, y: 900, display: display, onScreen: true)
        dev(runtime, #"{"dev":"along","pointer":[1400,300]}"#)
        XCTAssertEqual(sides(), ["macright"])
        let across = try XCTUnwrap(runtime.home.sync { runtime.latest?.pointer })
        XCTAssertTrue(across.x > 5 && across.y < 0, "now up and to its right: \(across)")

        place.now = nil
        dev(runtime, #"{"dev":"advance","ms":300}"#)
        dev(runtime, #"{"dev":"along","pointer":[1400,300]}"#)
        XCTAssertEqual(sides(), ["macright"], "put away: where its board was shown")
        XCTAssertEqual(snapshot().pointer, board.pointer(at: 1400, 300), "followed from the desk again")
        XCTAssertNotEqual(snapshot().pointer, across)
        XCTAssertEqual(AppSettings.load(from: dir).anchor, board, "the board's place was never touched")
    }

    /// The Mac as Boop's body, in the app's own window, follows the pointer
    /// as any body on the screen does. Its window closed, it's nowhere:
    /// it's sent no pointer, and never one measured from where a board was
    /// shown.
    func testTheMacsOwnBodyFollowsThePointerWhileItsWindowShows() throws {
        let clock = VirtualClock(t0)
        let place = Place()
        let runtime = try makeRuntime(clock: clock, onScreen: { place.now })
        func sent() -> Pointer? { runtime.home.sync { runtime.latest?.pointer } }
        dev(runtime, #"{"dev":"presence","idle_ms":0,"key_idle_ms":60000}"#)
        dev(runtime, #"{"dev":"along","pointer":[700,500],"display":[0,0,1500,1000]}"#)
        dev(runtime, #"{"dev":"anchor","at":[0,500]}"#)
        runtime.home.sync { runtime.rig.onTheMac = true }
        dev(runtime, #"{"dev":"along","pointer":[1400,300]}"#)
        XCTAssertNil(sent(), "closed: a board's place isn't the Mac's")
        XCTAssertNil(runtime.home.sync { runtime.core.macSide })

        let window = Anchor(x: 1200, y: 200, display: display, onScreen: true)
        place.now = window
        dev(runtime, #"{"dev":"advance","ms":300}"#)
        dev(runtime, #"{"dev":"along","pointer":[300,700]}"#)
        let way = try XCTUnwrap(sent(), "open: followed")
        XCTAssertEqual(way, window.pointer(at: 300, 700))
        XCTAssertTrue(way.x < 0 && way.y > 0, "down and to its left: \(way)")

        place.now = nil
        dev(runtime, #"{"dev":"advance","ms":300}"#)
        XCTAssertNil(sent(), "closed again")
    }

    /// Every fact reaches the board as a tag or `ptr`, from the dev lines
    /// headless reads in the Mac's place; in the transcript only music and
    /// a call starting and ending, as signals, never your hands, a scroll
    /// or the pointer; and none with the setting off. On a call the board is sent no
    /// volume and Boop speaks no take.
    func testWhatBoopNoticesIsTagsAndAPointerAndNothingElse() throws {
        let clock = VirtualClock(t0)
        let runtime = try makeRuntime(clock: clock)
        func snapshot() -> BoardState { runtime.home.sync { runtime.core.snapshot(at: clock.now) } }
        func logged() -> [Event] { runtime.home.sync { Array(runtime.harness.log.view(now: clock.now).events) } }
        dev(runtime, #"{"dev":"advance","ms":1000}"#)
        XCTAssertFalse(snapshot().when.contains { Tags.along.contains($0) })
        let before = logged()
        dev(runtime, #"{"dev":"presence","idle_ms":0,"key_idle_ms":60000}"#)
        dev(runtime, #"{"dev":"along","scroll_idle_ms":0}"#)
        XCTAssertTrue(snapshot().when.contains("scrolling") && !snapshot().when.contains("reading"))
        dev(runtime, #"{"dev":"along","scroll_idle_ms":60000,"sound":true}"#)
        dev(runtime, #"{"dev":"advance","ms":45000}"#)
        XCTAssertTrue(snapshot().when.contains("music") && snapshot().music)
        // The pointer: none until Boop knows where it sits.
        dev(runtime, #"{"dev":"along","pointer":[700,500],"display":[0,0,1500,1000]}"#)
        dev(runtime, #"{"dev":"along","pointer":[900,500]}"#)
        XCTAssertNil(snapshot().pointer)
        dev(runtime, #"{"dev":"anchor","at":[0,500]}"#)
        runtime.home.sync {}
        dev(runtime, #"{"dev":"along","pointer":[1000,500]}"#)
        // A move of the pointer alone is a `state` and nothing more: no status.
        var statuses = 0
        runtime.onChange = { _ in statuses += 1 }
        dev(runtime, #"{"dev":"along","pointer":[1000,500]}"#)
        runtime.home.sync {}
        XCTAssertEqual(statuses, 0, "the popover isn't told of the pointer")
        XCTAssertNotNil(runtime.home.sync { runtime.latest?.pointer }, "the board is")
        // Two moves within a quarter second: the second waits for the next.
        let first = try XCTUnwrap(snapshot().pointer)
        dev(runtime, #"{"dev":"along","pointer":[100,100]}"#)
        XCTAssertEqual(snapshot().pointer, first, "at most 4 a second")
        dev(runtime, #"{"dev":"along","pointer":[1000,500]}"#)
        let shown = try XCTUnwrap(snapshot().pointer)
        XCTAssertTrue(shown.x > 5 && shown.y == 0)
        XCTAssertTrue(snapshot().jsonLine.contains(#""ptr":[\#(shown.x),0]"#), snapshot().jsonLine)
        XCTAssertTrue(snapshot().when.contains("macright"))
        dev(runtime, #"{"dev":"advance","ms":3000}"#)
        XCTAssertNil(snapshot().pointer, "still 3 s: the eyes go back")
        XCTAssertFalse(snapshot().jsonLine.contains("ptr"))
        // A call: still, silent.
        dev(runtime, #"{"dev":"along","camera":true}"#)
        dev(runtime, #"{"dev":"advance","ms":5000}"#)
        XCTAssertTrue(snapshot().when.contains("oncall") && !snapshot().when.contains("music"))
        XCTAssertTrue(snapshot().jsonLine.contains(#""vol":0"#) && snapshot().vol > 0, "silent on the wire, the setting kept")
        XCTAssertTrue(runtime.home.sync { runtime.core.along.onCall })
        // Every Moment small on a call: once.
        let calmed = runtime.home.sync { runtime.player.calmed(Moment(anim: "task_complete", loops: 3, outcome: .success)) }
        XCTAssertEqual(calmed.loops, 1)
        let new = logged().filter { $0.seq > (before.last?.seq ?? 0) && $0.type != nil && $0["by"]?.string != StretchSource.name }
        XCTAssertEqual(new.map { "\($0.kind) \($0.specificType)" }, ["signal_start music", "signal_start on_call"],
                       "only music and the call, as signals; the call masks the board's music, not its signal")
        XCTAssertEqual(Tags.board.suffix(8), ["scrolling", "typingfast", "music", "scrollup", "oncall", "scrolldown", "macup", "speaking"],
                       "the newest tags last, so no pack's numbering of the others moves")
    }

    /// The logs and a bug report keep no timeline of you at the Mac: a
    /// `state` as they keep it has no pointer and none of the tags of what
    /// you scroll, play or record; the rest is as it was.
    func testTheLogsKeepNoTimelineOfYou() {
        let line = #"{"t":"state","base":"idle","mood":"calm","busy":0,"vol":0,"when":["day","typing","scrolling","music","oncall","scrollup","macup"],"ptr":[-3,4,1],"xp":2}"#
        XCTAssertEqual(BoardState.unnoticed(line),
                       #"{"t":"state","base":"idle","mood":"calm","busy":0,"vol":0,"when":["day","typing","macup"],"xp":2}"#)
        XCTAssertEqual(BoardState.unnoticed(#"{"t":"state","base":"idle","when":["scrolldown"]}"#), #"{"t":"state","base":"idle"}"#)
        let other = #"{"t":"do","id":3,"name":"call","args":{"w":"music"}}"#
        XCTAssertEqual(BoardState.unnoticed(other), other)
        XCTAssertEqual(BoardState.unloggedTags, Tags.along)
    }

    /// "Show Boop where it sits": Boop asks with its sign, the next touch on
    /// its face (a tap, a nose boop, a stroke, a lean) is where it sits and
    /// not a poke, care or a pass, and it says it got it; pressed again,
    /// with no tap in a minute, or with noticing turned off, it stops
    /// waiting.
    func testShowingBoopWhereItSits() throws {
        XCTAssertEqual(Runtime.placeMs, 60_000)
        XCTAssertLessThanOrEqual(Runtime.placeSign.count, Signs.maxLength)
        let clock = VirtualClock(t0)
        let runtime = try makeRuntime(clock: clock)
        func pokes() -> Int { runtime.home.sync { runtime.harness.log.view(now: clock.now).events.filter { $0.type == .poke }.count } }
        dev(runtime, #"{"dev":"along","pointer":[1400,990],"display":[0,0,1500,1000]}"#)
        dev(runtime, #"{"dev":"anchor","place":true}"#)
        runtime.home.sync {}
        XCTAssertTrue(runtime.home.sync { runtime.placing != nil })
        dev(runtime, #"{"dev":"tap"}"#)
        XCTAssertEqual(pokes(), 0, "the tap shows where it sits: no poke")
        let anchor = try XCTUnwrap(AppSettings.load(from: dir).anchor)
        XCTAssertEqual([anchor.x, anchor.y], [1400, 990])
        XCTAssertEqual(anchor.side, .left)
        XCTAssertTrue(runtime.home.sync { runtime.placing == nil && runtime.core.snapshot(at: clock.now).when.contains("macleft") })
        dev(runtime, #"{"dev":"tap"}"#)
        XCTAssertEqual(pokes(), 1, "the next tap is a poke again")
        // A nose boop or a stroke on its face is the touch too.
        func touches() -> Int {
            runtime.home.sync { runtime.harness.log.view(now: clock.now).events.filter { $0.type == .poke || $0.type == .gesture }.count }
        }
        for kind in ["nose", "ruffle", "lean"] {
            runtime.showWhereBoopSits()
            dev(runtime, #"{"dev":"along","pointer":[700,990]}"#)
            let was = touches()
            runtime.home.sync { runtime.gestured(kind) }
            XCTAssertEqual(touches(), was, "\(kind) is no touch then")
            XCTAssertTrue(runtime.home.sync { runtime.placing == nil }, kind)
            XCTAssertEqual(AppSettings.load(from: dir).anchor?.x, 700, kind)
            dev(runtime, #"{"dev":"along","pointer":[1400,990]}"#)
        }
        XCTAssertEqual(AppSettings.load(from: dir).anchor?.side, .up, "under the screen's middle: up")
        // Pressed twice: it stops. Left a minute: it stops.
        runtime.showWhereBoopSits()
        runtime.showWhereBoopSits()
        XCTAssertTrue(runtime.home.sync { runtime.placing == nil })
        runtime.showWhereBoopSits()
        dev(runtime, #"{"dev":"advance","ms":60000}"#)
        XCTAssertTrue(runtime.home.sync { runtime.placing == nil })
    }
}
