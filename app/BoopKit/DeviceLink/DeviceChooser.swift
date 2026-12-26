import Foundation
import LinkKit

/// Which body Boop talks to: its board, or the simulator, the board's
/// firmware on this Mac's screen in a window of the app's own
/// (simulator/README.md), for when there's no board.
public enum DeviceChoice: String, Sendable {
    case board
    case simulator
}

/// The device link when there's a choice of device, and the rule for which
/// body Boop has now, since it speaks from wherever its body is:
///
/// | What you chose | Boop's body, and its speaker |
/// | --- | --- |
/// | A board (`selectBoard`), or the simulator | That one alone. While it's gone Boop is silent, and the app says so |
/// | No board yet, or none looked for | The Mac (`mac`): the quiet board behind the app's own window, heard. A board that turns up takes over |
///
/// Nothing above it knows which it is: changing over is a drop and a new
/// connection, as a board swapped for another is, so there's never more
/// than one. The simulator, chosen, stays the choice until the board is
/// chosen again (the app keeps it from launch to launch), and the board
/// isn't looked for meanwhile.
public final class DeviceChooser: Transport, @unchecked Sendable {
    /// The Mac's own link's name (`Transport.name`).
    public static let macName = "mac"
    /// None when no board is looked for.
    private let board: Transport?
    /// The simulator's link, made each time it's chosen.
    private let makeSimulator: @Sendable () -> Transport
    /// The Mac's own, made each time it takes over; nil where it never does.
    private let makeMac: (@Sendable () -> Transport)?
    private let log: @Sendable (String) -> Void
    private let lock = NSLock()
    private var simulator: Transport?
    private var onLine: (@Sendable (String) -> Void)?
    private var onConnection: (@Sendable (Bool) -> Void)?
    private var onChoice: (@Sendable (DeviceChoice) -> Void)?
    private var started = false
    /// Goes up at every change, so a transport no longer chosen is no longer heard.
    private var turn = 0
    private var up = false
    /// A board is the one you chose, here or not.
    private var selected: Bool
    /// The Mac's link while it's the body, and whether it's up.
    private var mac: Transport?
    private var macUp = false

    /// `simulator` makes the simulator's link each time it's chosen, and
    /// `mac` the Mac's own each time it takes over. `selected`: a board is
    /// the one you chose.
    public init(board: Transport?, simulator: @escaping @Sendable () -> Transport, mac: (@Sendable () -> Transport)? = nil,
                selected: Bool = true, log: @escaping @Sendable (String) -> Void = { _ in }) {
        self.board = board
        makeSimulator = simulator
        makeMac = mac
        self.selected = selected
        self.log = log
    }

    public var choice: DeviceChoice { lock.withLock { simulator == nil ? .board : .simulator } }
    /// The chosen device's link, connected or not.
    private var chosen: Transport? { lock.withLock { simulator ?? board } }
    /// The one Boop's body is on now.
    private var current: Transport? { lock.withLock { macUp ? mac : simulator ?? board } }

    public var name: String { current?.name ?? "none" }
    /// Why the chosen device can't be looked for, whoever is the body.
    public var trouble: TransportTrouble? { chosen?.trouble }
    /// The body's own: without it a stream or a blob is never
    /// paced, and Bluetooth gives the link up as stuck.
    public var backlog: Int { current?.backlog ?? 0 }
    public var holdsBacklog: Bool { current?.holdsBacklog ?? false }

    public func start(onLine: @escaping @Sendable (String) -> Void, onConnection: @escaping @Sendable (Bool) -> Void) {
        let turn = lock.withLock {
            self.onLine = onLine
            self.onConnection = onConnection
            started = true
            return self.turn
        }
        if let chosen { start(chosen, turn) }
        macIfNone()
    }

    public func send(_ line: String) { current?.send(line) }
    public func reconnect() { chosen?.reconnect() }

    public func stop() {
        let was = lock.withLock {
            started = false
            turn += 1
            return simulator ?? board
        }
        was?.stop()
        letTheMacGo()
    }

    /// Whether a board is the one you chose: once it's paired, until it's
    /// let go of.
    public func selectBoard(_ on: Bool) {
        lock.withLock { selected = on }
        if on { letTheMacGo() } else { macIfNone() }
    }

    /// Hears each change of device.
    public func onChoice(_ hear: @escaping @Sendable (DeviceChoice) -> Void) { lock.withLock { onChoice = hear } }

    /// Changes over to the board or the simulator. What the device was
    /// playing ends as a drop ends it.
    public func choose(_ choice: DeviceChoice) {
        guard choice != self.choice else { return }
        let (was, now, turn, started, wasUp, dropped, hear) = lock.withLock {
            let was = simulator ?? board
            simulator = choice == .simulator ? makeSimulator() : nil
            self.turn += 1
            defer { up = false }
            return (was, simulator ?? board, self.turn, self.started, up, onConnection, onChoice)
        }
        log("device: now \(choice == .simulator ? "the simulator" : "the board") (\(now?.name ?? "none"))")
        hear?(choice)
        guard started else { return }
        was?.stop()
        if wasUp { dropped?(false) }
        if let now { start(now, turn) }
        if choice == .simulator { letTheMacGo() } else { macIfNone() }
    }

    private func start(_ transport: Transport, _ turn: Int) {
        transport.start(onLine: { [weak self] line in
            guard let self, let heard = self.lock.withLock({ self.turn == turn ? self.onLine : nil }) else { return }
            heard(line)
        }, onConnection: { [weak self] up in
            guard let self, let changed = self.lock.withLock({ () -> (@Sendable (Bool) -> Void)? in
                guard self.turn == turn else { return nil }
                self.up = up
                return self.onConnection
            }) else { return }
            // One body at a time: the Mac's goes before the other comes.
            if up { letTheMacGo() }
            changed(up)
            if !up { macIfNone() }
        })
    }

    // MARK: The Mac as the body

    /// The Mac is the body when you chose no other and no board is here.
    private func macIfNone() {
        guard let mac = lock.withLock({ () -> Transport? in
            guard started, simulator == nil, board == nil || !selected, !up, self.mac == nil else { return nil }
            self.mac = makeMac?()
            return self.mac
        }) else { return }
        log("device: no board chosen, so this Mac is \(BoopDevice.app)'s body")
        mac.start(onLine: { [weak self, weak mac] line in
            guard let self, let heard = self.lock.withLock({ self.macUp && self.mac === mac ? self.onLine : nil }) else { return }
            heard(line)
        }, onConnection: { [weak self, weak mac] up in
            guard let self, let changed = self.lock.withLock({ () -> (@Sendable (Bool) -> Void)? in
                guard let mac, self.mac === mac, self.macUp != up else { return nil }
                self.macUp = up
                return self.onConnection
            }) else { return }
            changed(up)
        })
    }

    private func letTheMacGo() {
        let (mac, dropped) = lock.withLock { () -> (Transport?, (@Sendable (Bool) -> Void)?) in
            defer { self.mac = nil; macUp = false }
            return (self.mac, macUp ? onConnection : nil)
        }
        dropped?(false)
        mac?.stop()
    }
}
