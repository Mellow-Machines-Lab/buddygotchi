import AppKit
import BoopKit
import Foundation
import LinkKit

/// The Boop the app's own windows show, live.
///
/// With Boop's body on the screen, it is that Boop: the same board, its
/// picture shown here as it draws it (`follow`). So the two can't differ.
/// With Boop on a real board, whose screen the Mac can't see, it's a quiet
/// board of its own that hears every message the real one is sent, and what
/// that one did by itself (`Runtime.onBoardLine`, `onBoardTap`,
/// `onBoardListening`). With no board at all, that quiet board is Boop's
/// body itself (`plug`): heard, and on the runtime's link as any board is,
/// whether or not a window shows it. Onboarding's has no
/// board behind it, so it says what its views show itself, again as often
/// as a link does, and plays its own reactions. A quiet board is silent,
/// and nothing it says comes back: it can't play a reaction on the real
/// one, pick a mood or end a reaction.
///
/// Every view showing it draws the same picture, so the slime carries on
/// from act to act in onboarding, with no page to load again.
@MainActor
final class SlimeFeed: NSObject, ObservableObject {
    /// It shows a board's Boop (the popover's), not its views' snapshots.
    let mirrorsBoard: Bool
    /// Its own quiet board, made when it's first shown or preloaded.
    private(set) var quiet: BoardPage?
    /// Boop's body on the screen, while it's there: then this is what it shows.
    private(set) var body: BoardPage?
    /// The views showing it, and the newest, the only one whose updates count.
    private let views = NSHashTable<SlimeFaceView>.weakObjects()
    private(set) weak var holder: SlimeFaceView?
    /// What it last drew, for a new view to start with.
    private(set) var picture: BoardPage.Picture?
    /// How many it has shown, for `WindowCheck`.
    private(set) var shownCount = 0
    private var ready = false
    /// The runtime's link to it, while it's Boop's body.
    private var link: MacLink?
    private var visible = false
    /// Where it is on the screen while it's Boop's body and shows, for its
    /// eyes to follow your pointer.
    nonisolated let place = BodyPlace()
    /// The latest `state` sent, a quiet board's first message.
    private var state: String?
    /// The mood its page gives it, awake, whatever its board's lines say.
    private var mood: String?
    /// A quiet board off screen draws nothing, so it's sent no `state`: the
    /// latest waits, and goes before the next other line or as it's shown.
    private(set) var stateHeld = false
    /// It has had a line from the board's link. Until then (no runtime yet)
    /// it shows its views' snapshot.
    private var heardBoard = false
    /// With no board behind it, the latest `state` again, as a link's keepalive.
    private var keepalive: Timer?
    /// Boop in a state, for SwiftUI's synchronous snapshot path, which
    /// waits for no page.
    var stillStage: ((BoardState) -> NSImage?)?
    var didFail: ((String) -> Void)?
    /// What its quiet board made of your mouse (`touch`), as a board's line.
    var onTouched: ((String) -> Void)?

    init(mirrorsBoard: Bool = false) { self.mirrorsBoard = mirrorsBoard }

    isolated deinit {
        keepalive?.invalidate()
        quiet?.close()
    }

    /// The build can show Boop. One with no Emscripten can't, and the
    /// popover then draws the still face.
    nonisolated static var canShow: Bool { BoardPage.folder != nil }

    /// Starts Boop before any view shows it, so the first one shows it at once.
    func preload() {
        guard body == nil, quiet == nil, Self.canShow else { return }
        let page = BoardPage(.free)
        quiet = page
        ready = false
        page.onPicture = { [weak self] in self?.show($0) }
        page.onLost = { [weak self] in
            self?.ready = false
            self?.link?.plugged(false)
        }
        page.onMessage = { [weak self] message in
            if message["ready"] != nil { self?.started() }
            if let line = message["line"] as? String { self?.link?.heard(line) }
            if let line = message["touched"] as? String { self?.onTouched?(line) }
            if let why = message["failed"] as? String { self?.didFail?(why) }
        }
    }

    /// Its quiet board's page has loaded.
    private func started() {
        ready = true
        if let state { post(state) }
        call("window.boop.shown(on)", ["on": visible])
        live()
        guard !mirrorsBoard else { return }
        keepalive?.invalidate()
        keepalive = Timer.scheduledTimer(withTimeInterval: Double(DeviceLink.keepaliveMs) / 1000, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { if let self, let state = self.state { self.post(state) } }
        }
    }

    // MARK: Boop's body

    /// There's no board, so Boop's body is this one: it's plugged into
    /// `link` once its page has the voice.
    func plug(_ link: MacLink) {
        self.link = link
        preload()
        live()
    }

    /// Boop's body is elsewhere again: a mirror from now on, which says to
    /// its end what it was saying.
    func unplug(_ link: MacLink) {
        guard self.link === link else { return }
        self.link = nil
        placed()
        call("window.boop.live(false)")
    }

    private func live() {
        guard ready, let quiet, let link else { return }
        // Its page is Boop's own voice, never your music.
        if let web = quiet.webView { OwnSound.shared.add(web) }
        quiet.run("await window.boop.live(true)") { [weak self] result in
            guard let self, self.link === link, quiet === self.quiet else { return }
            if case .failure(let error) = result { didFail?(error.localizedDescription) } else { link.plugged(true) }
        }
    }

    /// Says where it is (`place`), at every picture, so it's right wherever
    /// its window or its page puts it: nowhere unless it's Boop's body and
    /// a view shows it.
    private func placed() {
        guard link != nil, body == nil, visible, let holder else { return place.clear() }
        place.set(holder.convert(holder.bounds, to: nil), in: holder.window)
    }

    /// A line for Boop's body, from the runtime's link.
    func send(_ line: String, from link: MacLink) {
        guard self.link === link, let line = BoardState.withoutCards(line) else { return }
        call("window.boop.send(line)", ["line": line])
    }

    /// Shows Boop's body on the screen from now on, or, with none there any
    /// more, a quiet board of its own again, in the state Boop is in. The
    /// last picture stays up until the next one comes.
    func follow(_ page: BoardPage?) {
        // The same page again is its board reset, which shares nothing yet.
        if let page, page === body { return page.share(visible) }
        guard page != nil || body != nil else { return }
        body?.onPicture = nil
        body?.share(false)
        body = page
        guard let page else {
            stateHeld = false
            if visible || picture != nil || link != nil { preload() }
            return
        }
        quiet?.close()
        quiet = nil
        ready = false
        link?.plugged(false)
        page.onPicture = { [weak self] in self?.show($0) }
        page.share(visible)
        placed()
    }

    // MARK: Its views

    /// `view` shows it from now on, starting with what it last drew.
    func add(_ view: SlimeFaceView) {
        preload()
        views.add(view)
        holder = view
        if let picture {
            view.show(picture, fades: false)
        }
    }

    /// `view` is going. It's off screen only when the newest one goes: one
    /// left behind has nothing to say.
    func remove(_ view: SlimeFaceView) {
        views.remove(view)
        guard holder === view else { return }
        holder = nil
        show(false)
    }

    private func show(_ picture: BoardPage.Picture) {
        shownCount += 1
        let first = self.picture == nil
        self.picture = picture
        for view in views.allObjects { view.show(picture, fades: first) }
        placed()
    }

    /// Stops for good.
    func close() {
        keepalive?.invalidate()
        keepalive = nil
        quiet?.close()
        quiet = nil
        body?.share(false)
        body?.onPicture = nil
        body = nil
        holder = nil
        ready = false
        placed()
    }

    // MARK: What it's told

    /// A message the board got, as its link sent it.
    func send(_ line: String) {
        if mirrorsBoard { heardBoard = true }
        if let line = BoardState.withoutCards(line) { post(line) }
    }

    /// Boop's body on the screen has had it already, on its own link.
    private func post(_ line: String) {
        let isState = line.hasPrefix(#"{"t":"state""#)
        if isState { state = line }
        guard body == nil, link == nil else { return }
        if isState, mirrorsBoard, picture != nil, !visible { return stateHeld = true }
        if isState { stateHeld = false } else { sendHeld() }
        call("window.boop.send(line)", ["line": isState ? dressed(line) : line])
    }

    private func sendHeld() {
        guard stateHeld, let state else { return }
        stateHeld = false
        call("window.boop.send(line)", ["line": dressed(state)])
    }

    /// A `state` with its page's mood on. A quote in a name is escaped, so
    /// only the keys themselves match.
    private func dressed(_ state: String) -> String {
        guard let mood else { return state }
        return state.replacingOccurrences(of: #""mood":"[^"]*""#, with: #""mood":"\#(mood)""#, options: .regularExpression)
            .replacingOccurrences(of: #""base":"asleep""#, with: #""base":"idle""#)
    }

    /// What `view` shows, and whether it's on screen. A board's Boop shows
    /// what the board's lines say instead, once there are any.
    func update(_ snapshot: BoardState, mood: String? = nil, visible: Bool, from view: SlimeFaceView) {
        guard holder === view else { return }
        if self.mood != mood {
            self.mood = mood
            if let state { post(state) }
        }
        if !mirrorsBoard || !heardBoard, state != snapshot.jsonLine { post(snapshot.jsonLine) }
        show(visible)
    }

    /// Whether it's on screen: it draws only then. The popover says so as
    /// it opens, before its views catch up, so it draws where Boop is now
    /// before it's seen.
    func show(_ on: Bool) {
        guard visible != on else { return }
        visible = on
        placed()
        if let body {
            body.share(on)
        } else {
            if on { sendHeld() }
            call("window.boop.shown(on)", ["on": on])
        }
    }

    /// A tap on the board, which a quiet one takes as its own, as the board
    /// did: a finger on its screen, or BOOT (`button`).
    func tap(button: Bool) {
        guard body == nil, link == nil else { return }
        call("window.boop.tap(button)", ["button": button])
    }
    /// A gesture the board felt, which a quiet one plays too, but for lying
    /// face down: the window is still there to be seen.
    func felt(_ gesture: String) {
        guard body == nil, link == nil, gesture != "facedown", gesture != Core.dismissGesture else { return }
        call("window.boop.felt(gesture)", ["gesture": gesture])
    }
    /// Your mouse, a finger on its panel, so far across and down it (0 to
    /// 1), or lifted. Boop's body on the screen feels it as itself; a quiet
    /// board says what it felt (`onTouched`).
    func touch(_ at: CGPoint?) {
        let arguments = at.map { ["x": Double($0.x), "y": Double($0.y)] } ?? [:]
        if let body { return body.run(at == nil ? "window.release()" : "window.touch(x, y)", arguments) }
        call(at == nil ? "window.boop.release()" : "window.boop.touch(x, y)", arguments)
    }
    /// A click on onboarding's Boop: it pokes back, as the board does.
    func poke() { tap(button: false) }

    /// Push-to-talk on the board's BOOT, which shows `listening` at once by
    /// itself: a quiet board plays it as the `do` it is.
    func listening() { play(Moment(anim: BoopDevice.listening), .now) }
    /// One of onboarding's reactions, as the brain's are sent.
    func reaction(_ reaction: Moment) { play(reaction, .next) }
    /// One of onboarding's pretend agent's words come forward (a `call`'s
    /// `args`), as the work stream sends one.
    func call(_ args: JSONObject) {
        post(Wire.do(id: 0, name: BoopDevice.call, play: .next, ttl: BoopDevice.callTTL, args: args))
    }

    /// A `do` no link sent, with no id, since nothing it says comes back.
    private func play(_ reaction: Moment, _ play: Wire.Play) {
        post(Wire.do(id: 0, name: reaction.name, play: play, ttl: BoopDevice.ttl(reaction), args: reaction.args))
    }

    /// Runs a line of the quiet board's script.
    private func call(_ script: String, _ arguments: [String: Any] = [:]) {
        guard ready, let quiet else { return }
        quiet.run(script, arguments) { [weak self] result in
            guard quiet === self?.quiet, case .failure(let error) = result else { return }
            self?.didFail?(error.localizedDescription)
        }
    }
}

/// The link to the quiet board behind the app's window while it's Boop's
/// body, which it is with no board and no simulator (`DeviceChooser`).
final class MacLink: Transport, @unchecked Sendable {
    let name = DeviceChooser.macName
    private let feed: SlimeFeed
    private let lock = NSLock()
    private var onLine: (@Sendable (String) -> Void)?
    private var onConnection: (@Sendable (Bool) -> Void)?
    private var up = false

    init(_ feed: SlimeFeed) { self.feed = feed }

    func start(onLine: @escaping @Sendable (String) -> Void, onConnection: @escaping @Sendable (Bool) -> Void) {
        lock.withLock {
            self.onLine = onLine
            self.onConnection = onConnection
        }
        DispatchQueue.main.async { self.feed.plug(self) }
    }

    func send(_ line: String) { DispatchQueue.main.async { self.feed.send(line, from: self) } }
    func reconnect() {}

    func stop() {
        lock.withLock { onLine = nil; onConnection = nil; up = false }
        DispatchQueue.main.async { self.feed.unplug(self) }
    }

    /// A line the board said.
    func heard(_ line: String) { lock.withLock { onLine }?(line) }

    /// Its page has it running, or lost it.
    func plugged(_ on: Bool) {
        let changed = lock.withLock { () -> (@Sendable (Bool) -> Void)? in
            guard up != on else { return nil }
            up = on
            return onConnection
        }
        changed?(on)
    }
}
