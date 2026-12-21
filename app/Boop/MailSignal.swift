import AppKit
import CoreServices

/// An optional local signal. Mail is never launched or asked to fetch
/// messages. The only data that leaves this class is a single arrival.
@MainActor
final class MailSignal: ObservableObject {
    private static let key = "agenda.mail"
    @Published private(set) var enabled: Bool
    @Published private(set) var status: String
    var onArrival: (() -> Void)?
    private var watching = false
    @Published private(set) var asking = false
    @Published private var access: OSStatus?
    private var accessCheck = 0
    private var generation = 0
    private var loop: Task<Void, Never>?
    private let reader = MailReader()

    init() {
        let saved = UserDefaults.standard.bool(forKey: Self.key)
        enabled = saved
        status = saved ? "Paused" : "Off"
    }

    var needsAccess: Bool {
        guard let access else { return false }
        return access == errAEEventWouldRequireUserConsent || access == errAEEventNotPermitted
    }

    var connectionStatus: String {
        if asking { return "Checking access…" }
        if let access, access == errAEEventNotPermitted { return Self.accessHint }
        if let access, access == errAEEventWouldRequireUserConsent { return "Apple Mail needs permission." }
        if enabled && status == "Paused" {
            if access == noErr { return "Access granted. Alerts are paused." }
            if Self.mailPID == nil { return "Open Apple Mail to check access." }
            return "Alerts are paused. Mail access is unverified."
        }
        return status
    }

    // Check permission independently of the alert gate. This cannot
    // prompt, start Mail, fetch a message or advance the unread baseline.
    func checkAccess() {
        guard !asking else { return }
        accessCheck += 1
        guard let pid = Self.mailPID else { access = nil; return }
        let check = accessCheck
        Task {
            let result = await reader.permission(pid, prompt: false)
            guard accessCheck == check, pid == Self.mailPID else { return }
            access = result
        }
    }

    /// The only path allowed to request Automation permission.
    func enable(_ permissionPrompt: @escaping (Bool) -> Void) {
        guard (!enabled || needsAccess), !asking else { return }
        guard let pid = Self.mailPID else {
            status = "Open Apple Mail, then try again."
            return
        }
        accessCheck += 1
        let request = accessCheck
        loop?.cancel()
        loop = nil
        asking = true
        status = "Checking access…"
        Task {
            guard accessCheck == request else { return }
            guard pid == Self.mailPID else {
                asking = false
                status = "Open Apple Mail, then try again."
                return
            }
            permissionPrompt(true)
            defer { permissionPrompt(false) }
            let result = await reader.permission(pid, prompt: true)
            guard accessCheck == request else { return }
            asking = false
            access = result
            guard result == noErr else {
                // A failed reconnect must not forget a previous opt-in.
                // A first connection still requires a successful grant.
                if enabled { restart() }
                status = Self.accessHint
                return
            }
            enabled = true
            UserDefaults.standard.set(true, forKey: Self.key)
            restart()
        }
    }

    func disable() {
        accessCheck += 1
        access = nil
        asking = false
        enabled = false
        UserDefaults.standard.removeObject(forKey: Self.key)
        restart()
    }

    func observe(_ allowed: Bool) {
        guard watching != allowed else { return }
        watching = allowed
        if enabled && !asking { restart() }
    }

    private static let accessHint = "Check Apple Mail access in System Settings → Privacy & Security → Automation."

    private static var mailPID: pid_t? {
        NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.mail").first {
            !$0.isTerminated && $0.bundleURL?.path == "/System/Applications/Mail.app"
        }?.processIdentifier
    }

    private func restart() {
        generation += 1
        loop?.cancel()
        loop = nil
        guard enabled else { status = "Off"; return }
        guard watching else { status = "Paused"; return }
        status = "Checking Apple Mail…"
        let session = generation
        loop = Task { [weak self] in
            var window = MailWindow()
            while !Task.isCancelled {
                guard let self, session == self.generation else { return }
                if let pid = Self.mailPID {
                    let now = Date()
                    let since = window.start(pid: pid, at: now)
                    let result = await self.reader.recent(pid, since: since, until: now)
                    guard !Task.isCancelled, session == self.generation else { return }
                    switch result {
                    case .denied(let access):
                        // macOS may require consent again after an update.
                        // Keep the preference and start silently on regrant.
                        window = MailWindow()
                        self.access = access
                        self.status = Self.accessHint
                    case .failed:
                        window = MailWindow()
                        self.status = "Mail unavailable. Trying again shortly."
                    case .ids(let ids):
                        guard pid == Self.mailPID else { window = MailWindow(); continue }
                        if self.access != noErr { self.access = noErr }
                        self.status = "Watching Apple Mail for new arrivals"
                        if window.record(ids, pid: pid, at: now) { self.onArrival?() }
                    }
                } else {
                    window = MailWindow()
                    self.status = "Waiting for Apple Mail to open"
                }
                try? await Task.sleep(for: .seconds(30))
            }
        }
    }
}

/// Numeric Mail IDs stay in memory briefly. A fresh connection, a gap,
/// a clock jump or a Mail restart silently establishes a new baseline.
private struct MailWindow {
    private var last: (pid: pid_t, date: Date)?
    private var seen: [Int64: Date] = [:]

    private func previous(_ pid: pid_t, _ now: Date) -> Date? {
        guard let last, last.pid == pid,
              (0...65).contains(now.timeIntervalSince(last.date)) else { return nil }
        return last.date
    }

    func start(pid: pid_t, at now: Date) -> Date {
        // A short overlap catches slightly late deliveries. The initial
        // baseline is wider than any subsequent query.
        previous(pid, now)?.addingTimeInterval(-30) ?? now.addingTimeInterval(-95)
    }

    mutating func record(_ ids: Set<Int64>, pid: pid_t, at now: Date) -> Bool {
        let established = previous(pid, now) != nil
        if !established { seen.removeAll() }
        seen = seen.filter { now.timeIntervalSince($0.value) < 120 }
        let arrived = established && ids.contains { seen[$0] == nil }
        for id in ids { seen[id] = now }
        last = (pid, now)
        return arrived
    }
}

/// Restrict core/getd to the Inbox in an existing process. The Mail
/// dictionary supplies the four-character codes for its own properties.
private actor MailReader {
    typealias D = NSAppleEventDescriptor
    enum Poll: Sendable { case ids(Set<Int64>), failed, denied(OSStatus) }

    func permission(_ pid: pid_t, prompt: Bool) -> OSStatus {
        let target = D(processIdentifier: pid)
        return AEDeterminePermissionToAutomateTarget(target.aeDesc, AEEventClass(kAECoreSuite),
                                                     AEEventID(kAEGetData), prompt)
    }

    func recent(_ pid: pid_t, since: Date, until: Date) -> Poll {
        let target = D(processIdentifier: pid)
        let access = AEDeterminePermissionToAutomateTarget(target.aeDesc, AEEventClass(kAECoreSuite),
                                                          AEEventID(kAEGetData), false)
        if access == errAEEventNotPermitted || access == errAEEventWouldRequireUserConsent { return .denied(access) }
        guard access == noErr, !Task.isCancelled,
              let spec = Self.query(since: since, until: until) else { return .failed }
        let request = D(eventClass: AEEventClass(kAECoreSuite), eventID: AEEventID(kAEGetData),
                        targetDescriptor: target, returnID: AEReturnID(kAutoGenerateReturnID),
                        transactionID: AETransactionID(kAnyTransactionID))
        request.setParam(spec, forKeyword: AEKeyword(keyDirectObject))
        let quiet = D.SendOptions(rawValue: UInt(kAEDoNotPromptForUserConsent))
        guard let reply = try? request.sendEvent(options: [.waitForReply, .neverInteract, .dontRecord, quiet], timeout: 3),
              reply.paramDescriptor(forKeyword: AEKeyword(keyErrorNumber))?.int32Value ?? 0 == 0,
              let list = reply.paramDescriptor(forKeyword: AEKeyword(keyDirectObject)),
              let ids = Self.ids(list) else { return .failed }
        return .ids(ids)
    }

    static func ids(_ list: D) -> Set<Int64>? {
        guard list.descriptorType == typeAEList, list.numberOfItems <= 1000 else { return nil }
        var ids = Set<Int64>()
        for i in 0..<list.numberOfItems {
            guard let value = list.atIndex(i + 1),
                  value.descriptorType == typeSInt32 || value.descriptorType == typeSInt64,
                  let id = value.stringValue.flatMap(Int64.init), id > 0 else { return nil }
            ids.insert(id)
        }
        return ids
    }

    static func query(since: Date, until: Date) -> D? {
        func code(_ word: String) -> OSType {
            word.utf8.reduce(0) { $0 << 8 | UInt32($1) }
        }
        func record(_ type: OSType, _ fields: [(String, D)]) -> D? {
            let r = D.record()
            for (key, value) in fields { r.setDescriptor(value, forKeyword: code(key)) }
            return r.coerce(toDescriptorType: type)
        }
        func object(_ kind: String, _ from: D, _ form: String, _ select: D) -> D? {
            record(OSType(typeObjectSpecifier), [
                ("want", D(typeCode: code(kind))), ("from", from),
                ("form", D(enumCode: code(form))), ("seld", select)
            ])
        }
        func property(_ key: String, of parent: D) -> D? {
            object("prop", parent, "prop", D(typeCode: code(key)))
        }
        guard let inbox = property("inmb", of: D.null()),
              let item = D(descriptorType: OSType(typeObjectBeingExamined), data: Data()) else { return nil }
        let terms = D.list()
        let filters = [("rdrc", kAEGreaterThanEquals, D(date: since)), ("rdrc", kAELessThanEquals, D(date: until)),
                       ("isrd", kAEEquals, D(boolean: false)), ("isjk", kAEEquals, D(boolean: false)),
                       ("isdl", kAEEquals, D(boolean: false))]
        for (key, op, operand) in filters {
            guard let lhs = property(key, of: item),
                  let cmp = record(OSType(typeCompDescriptor), [
                    ("obj1", lhs), ("relo", D(enumCode: OSType(op))),
                    ("obj2", operand)
                  ]) else { return nil }
            terms.insert(cmp, at: 0)
        }
        guard let test = record(OSType(typeLogicalDescriptor), [
            ("logc", D(enumCode: code("AND "))), ("term", terms)
        ]), let messages = object("mssg", inbox, "test", test) else { return nil }
        return property("ID  ", of: messages)
    }
}
