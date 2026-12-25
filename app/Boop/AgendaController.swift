import AppKit
import BoopKit
import EventKit
import MellowHarness

/// Your alerts: when each is due, and where it shows. With Boop's body in
/// the Mac's window, a card there. With a board, Boop tells of it itself
/// (`Runtime.alertTold`), with no card. With no body at all, a card under
/// the menu-bar icon (`AlertCard`).
/// The window owns personal signs. It never gives an event, title or
/// other private field to a hook, the brain, a log or the board link.
/// Each card about to show is your alert, a signal of a few facts
/// (`CalendarSource`'s `calendar_alert`, `BadgesSource`'s `mail_alert`):
/// the rules say whether it may show (`rules`, `Runtime.alert`), and a
/// card that shows is logged then (`Runtime.alertShown`). Its words stay
/// here, in memory.
@MainActor
final class AgendaController: NSObject, ObservableObject {
    typealias Kind = AgendaEntry.Kind
    static let shared = AgendaController()
    private let reader = CalendarReader()
    private var plan = Agenda()
    /// What you chose (`AppSettings.alerts`), and how a change is kept.
    @Published private(set) var alerts = AppSettings.Alerts()
    private var keep: ((@escaping @Sendable (inout AppSettings) -> Void) -> Void)?
    /// Which alerts have shown, as fingerprints, in Boop's folder.
    private var receipts: URL?
    private var timer: Timer?
    private var fetching = false
    private var generation = 0
    private var refreshAt = Date.distantPast
    private var readyAt = Date.distantFuture
    private var lastPoll: Date?
    private var sequence = 0
    private var allowed = false
    /// Whether you're at the Mac (`CrewSnapshot.agendaHere`).
    private var here = true
    private var lastAccess = [Bool]()
    private var nextAt = Date.distantPast
    /// The card offered: asked about, then shown.
    private var pending: Pending?
    /// The rules your alerts go by: asked whether a card may show, and
    /// told when it showed, which they log. With none, every card shows.
    weak var rules: Runtime?
    let mail = MailSignal()
    /// The meetings' reader, handed the calendars picked while the
    /// meeting alerts are on (`Agenda.meetingCalendars`).
    var meetings: MeetingsReader? {
        didSet { pickMeetings() }
    }
    var showToday: (() -> Void)?
    private var voice = Voice.NotificationRotation(seed: .random(in: .min ... .max))
    private var address: AddressTitle?
    private var swears = false
    private var mailDue: Date?
    private var nextMail = Date.distantPast
    private var send: (([String: Any]?) -> Void)?
    /// A board is Boop's body, so there's no card and Boop tells of each
    /// alert itself. Never while the window's body is there.
    private var onBoard = false
    /// Shows a card under the menu-bar icon, or takes it down: where an
    /// alert goes while Boop has no body. Nil during setup.
    var card: (([String: Any]?) -> Void)?
    private var byCard = false
    @Published private(set) var today = [AgendaEntry]()

    private struct Pending {
        let token: Int
        let kind: String
        let heading: String
        let detail: String
        let sign: Agenda.Sign?
        /// Its own key, which says nothing of it, and its alert, made with
        /// whether its line calls you by your title.
        let key: String
        var alert: Signal.Report?
        var line: Voice.NotificationRotation.Line?
        /// Its line came late: Boop's own words never came (one voice), so
        /// the recorded take plays alone, once, while the card shows.
        var late = false
        /// Boop's own words for it are owed (one voice): the page keeps
        /// the band over their Moment; and when that ended (said, dropped,
        /// or its take played late), so the card stays while they play.
        var owed = false
        var settled: Date?
        let offered = Date()
        /// Whether the rules let it show, and it did.
        var shown = false
        var seen: Date?
        var payload: [String: Any] {
            var data: [String: Any] = ["token": token, "kind": kind, "heading": heading, "detail": detail]
            if let line {
                data["voice"] = line.id
                data["explicit"] = line.explicit
                if late { data["late"] = true }
            }
            if owed { data["owed"] = true }
            return data
        }
    }

    private override init() {
        super.init()
        mail.onArrival = { [weak self] in self?.arrived() }
        mail.onChoice = { [weak self] on in self?.change { $0.mail = on } }
    }

    /// Your choices and what has shown, from Boop's folder. `keep` changes
    /// Settings (`AppModel.change`).
    func open(stateDir: URL, keep: @escaping (@escaping @Sendable (inout AppSettings) -> Void) -> Void) {
        self.keep = keep
        let file = stateDir.appendingPathComponent("alerts-shown.json")
        receipts = file
        if let kept = AppSettings.load(from: stateDir).alerts {
            alerts = kept
        } else if AppSettings.mayChangeHooks(stateDir) {
            takeOldChoices()
        }
        plan = Agenda(saved: try? Data(contentsOf: file))
        mail.restore(alerts.mail)
        pickMeetings()
    }

    /// The choices from before `settings.json` had them (2026-12-22), once.
    /// They were kept per app, not per folder, so a copy on a folder of
    /// its own never takes them.
    private func takeOldChoices() {
        let old = UserDefaults.standard
        var alerts = AppSettings.Alerts()
        alerts.mail = old.bool(forKey: "agenda.mail")
        alerts.calendars = Set(old.stringArray(forKey: "agenda.events") ?? [])
        alerts.reminders = Set(old.stringArray(forKey: "agenda.reminders") ?? [])
        if let kinds = old.stringArray(forKey: "agenda.kinds") { alerts.kinds = Set(kinds.compactMap(Kind.init(rawValue:))) }
        alerts.spoken = old.object(forKey: "agenda.spoken") as? Bool ?? true
        if let shown = old.data(forKey: "agenda.receipts"), let receipts { try? shown.write(to: receipts, options: .atomic) }
        change { [alerts] in $0 = alerts }
    }

    private func change(_ edit: @escaping @Sendable (inout AppSettings.Alerts) -> Void) {
        edit(&alerts)
        let now = alerts
        keep? { $0.alerts = now }
    }

    /// What the alerts' lines go by: what the soul calls you, and whether
    /// it swears.
    func use(_ status: Runtime.Status) {
        useBoard(status.connected && !status.onTheMac, here: status.here)
        guard swears != status.swears || address != status.calls else { return }
        (swears, address) = (status.swears, status.calls)
        stopLine()
    }

    /// A board came (`linked`) or went, and with neither it nor the window's
    /// body, the card. What holds an alert there is the rules' to say as
    /// each is asked about, so it's always allowed to ask.
    private func useBoard(_ linked: Bool, here: Bool) {
        if !linked, onBoard { disconnect() }
        if linked, send == nil || byCard {
            connect { _ in }
            onBoard = true
            allow(true)
        } else if send == nil, let card {
            connect(card)
            byCard = true
            allow(true)
        }
        if onBoard || byCard { self.here = here }
    }

    /// Whether you're at the Mac, from the window's own snapshot.
    func presence(_ snapshot: CrewSnapshot) { here = snapshot.agendaHere }

    func setSpoken(_ value: Bool) {
        change { $0.spoken = value }
        stopLine()
    }

    private func stopLine() {
        if pending?.line != nil || pending?.shown == false { withdraw() }
    }

    func stopMail() {
        mail.disable()
        mailDue = nil
        if pending?.kind == "mail" { withdraw() }
    }

    private func line(_ kind: String, from rotation: inout Voice.NotificationRotation,
                      addressing: Bool = true) -> Voice.NotificationRotation.Line? {
        guard alerts.spoken else { return nil }
        return rotation.pick(kind, title: addressing ? address : nil, swears: swears)
    }

    /// Offers `card`: its alert (`alert`, made with whether its line calls
    /// you by your title) goes to the rules first, and the card shows once
    /// they let it, with the line picked for it, and is logged then. Held,
    /// it's offered again at the next tick. One never answered goes as an
    /// unseen card does.
    private func offer(_ card: Pending, alert: (_ addressed: Bool) -> Signal.Report?) {
        var card = card, rotation = voice
        card.line = line(card.kind, from: &rotation)
        card.alert = alert(card.line?.id.contains(".majesty__") == true)
        pending = card
        startTimer()
        let token = card.token
        guard let rules, let report = card.alert else { return answered(token, true, writerWords: false) }
        rules.alert(report, key: card.key, carded: !onBoard, answer: { [weak self] ok, writerWords in
            DispatchQueue.main.async { self?.answered(token, ok, writerWords: writerWords) }
        })
    }

    /// `writerWords`: the writer speaks for Boop (one voice), so the card
    /// plays no recorded take and the writer is asked for its line instead;
    /// the card itself is the same.
    private func answered(_ token: Int, _ ok: Bool, writerWords: Bool) {
        guard var card = pending, card.token == token, !card.shown else { return }
        guard ok, allowed, let send else {
            pending = nil
            nextAt = Date()
            return
        }
        if onBoard, let report = card.alert {
            card.shown = true
            pending = card
            if card.kind == "mail" {
                mailDue = nil
                nextMail = Date().addingTimeInterval(90)
            }
            rules?.alertTold(report, key: card.key, spoken: alerts.spoken)
            return seen(token, open: false)
        }
        // The line picked at the offer, now the rotation's: nothing else
        // moved it meanwhile. In one voice, no line: no title said either.
        if writerWords {
            card.line = nil
            card.alert?.facts["addressed"] = "no"
        } else {
            card.line = line(card.kind, from: &voice)
        }
        card.shown = true
        card.owed = writerWords && alerts.spoken && card.alert != nil
        pending = card
        if card.kind == "mail" {
            mailDue = nil
            nextMail = Date().addingTimeInterval(90)
        }
        send(card.payload)
        guard let report = card.alert else { return }
        rules?.alertShown(report, key: card.key, writerWords: writerWords, spoken: alerts.spoken, fallback: { [weak self] in
            DispatchQueue.main.async { self?.spokenLate(token) }
        }, settled: { [weak self] in
            DispatchQueue.main.async { self?.settle(token) }
        })
    }

    /// One voice: Boop's own words for the card were said, or won't be:
    /// the card stays while they play, then goes as usual.
    private func settle(_ token: Int) {
        guard var card = pending, card.token == token, card.owed else { return }
        card.owed = false
        card.settled = Date()
        pending = card
        if allowed, let send { send(card.payload) }
    }

    /// One voice: Boop's own words for the card never came, so its
    /// recorded take plays now, alone, while the card still shows. Not by
    /// your title: the card's alert said it wasn't.
    private func spokenLate(_ token: Int) {
        guard var card = pending, card.token == token, card.shown, card.line == nil, allowed, let send else { return }
        card.owed = false
        card.settled = Date()
        card.line = line(card.kind, from: &voice, addressing: false)
        card.late = card.line != nil
        pending = card
        send(card.payload)
    }

    private func arrived() {
        let now = Date()
        guard mail.enabled, allowed, send != nil, now >= nextMail else { return }
        mailDue = now
        startTimer()
        tick()
    }

    private func showMail() {
        guard allowed, send != nil, pending == nil, mail.enabled, let arrival = mailDue,
              Date().timeIntervalSince(arrival) <= 45 else { return }
        sequence += 1
        let p = Pending(token: sequence, kind: "mail", heading: "New mail", detail: "Open Apple Mail", sign: nil,
                        key: "mail \(arrival.timeIntervalSince1970)")
        offer(p) { Agenda.mailAlert(addressed: $0) }
    }

    func selected(_ type: EKEntityType) -> Set<String> {
        type == .event ? alerts.calendars : alerts.reminders
    }

    func choose(_ id: String, type: EKEntityType, on: Bool) {
        var ids = selected(type)
        if on { ids.insert(id) } else { ids.remove(id) }
        select(ids, for: type)
    }

    // Commit a whole selection at once. Reconfiguring per row would cancel
    // the in-flight schedule read and withdraw any visible sign each time.
    func select(_ ids: Set<String>, for type: EKEntityType) {
        guard ids != selected(type) else { return }
        if type == .event {
            change { $0.calendars = ids }
            pickMeetings()
        } else {
            change { $0.reminders = ids }
        }
        configure()
    }

    func set(_ kind: Kind, on: Bool) {
        change { if on { $0.kinds.insert(kind) } else { $0.kinds.remove(kind) } }
        pickMeetings()
        configure()
    }

    private func pickMeetings() {
        meetings?.pick(Agenda.meetingCalendars(alerts.calendars, enabled: alerts.kinds))
    }

    func connect(_ send: @escaping ([String: Any]?) -> Void) {
        withdraw()
        (onBoard, byCard) = (false, false)
        self.send = send
        mail.observe(allowed)
        configure()
    }

    func disconnect() {
        withdraw()
        allowed = false
        (onBoard, byCard) = (false, false)
        mail.observe(false)
        mailDue = nil
        send = nil
        configure()
    }

    func allow(_ canShow: Bool) {
        guard canShow != allowed else { return }
        allowed = canShow
        mail.observe(canShow && send != nil)
        if !canShow {
            mailDue = nil
            withdraw()
        } else {
            readyAt = Date().addingTimeInterval(2)
            if timer != nil { refreshAt = .distantPast }
        }
    }

    private var calendarOn: Bool { !alerts.calendars.isEmpty && !alerts.kinds.isDisjoint(with: [.meeting, .invitation, .cancelled, .briefing]) }
    private var tasksOn: Bool { !alerts.reminders.isEmpty && !alerts.kinds.isDisjoint(with: [.reminder, .briefing]) }

    private func configure() {
        timer?.invalidate()
        timer = nil
        NotificationCenter.default.removeObserver(self)
        invalidate()
        if mailDue != nil { startTimer() }
        guard send != nil, calendarOn || tasksOn else { return }
        NotificationCenter.default.addObserver(self, selector: #selector(storeChanged),
                                               name: .EKEventStoreChanged, object: nil)
        for event in [NSNotification.Name.NSSystemClockDidChange, .NSSystemTimeZoneDidChange] {
            NotificationCenter.default.addObserver(self, selector: #selector(clockChanged), name: event, object: nil)
        }
        startTimer()
        tick()
    }

    private func startTimer() {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(timeInterval: 1, target: self, selector: #selector(tick),
                                     userInfo: nil, repeats: true)
    }

    @objc nonisolated private func storeChanged(_ note: Notification) {
        Task { @MainActor in self.changed() }
    }

    private func changed() {
        generation += 1
        refreshAt = .distantPast
    }

    @objc nonisolated private func clockChanged(_ note: Notification) {
        Task { @MainActor in self.invalidate() }
    }

    private func invalidate() {
        changed()
        withdraw()
        plan.replace([], at: Date())
        today = []
        readyAt = Date().addingTimeInterval(3)
    }

    private func withdraw() {
        if pending?.shown == true { send?(nil) }
        pending = nil
    }

    private func save() {
        if let receipts, let data = plan.saved, data != (try? Data(contentsOf: receipts)) {
            try? data.write(to: receipts, options: .atomic)
        }
    }

    func refresh() {
        guard send != nil, calendarOn || tasksOn else { return }
        changed()
        tick()
    }

    @objc private func tick() {
        guard let send else { return }
        let now = Date()
        if let due = mailDue, !mail.enabled || now.timeIntervalSince(due) > 45 { mailDue = nil }
        if calendarOn || tasksOn {
            let access = [calendarOn && EKEventStore.authorizationStatus(for: .event) == .fullAccess,
                          tasksOn && EKEventStore.authorizationStatus(for: .reminder) == .fullAccess]
            if access != lastAccess || lastPoll.map({ now.timeIntervalSince($0) > 65 }) == true {
                lastAccess = access
                invalidate()
            }
            lastPoll = now
            if !fetching && now >= refreshAt && access.contains(true) {
                let request = generation
                fetching = true
                refreshAt = now.addingTimeInterval(60)
                reader.read(events: access[0] ? alerts.calendars : [], reminders: access[1] ? alerts.reminders : [], now: now) { [weak self] items in
                    guard let self else { return }
                    self.fetching = false
                    guard request == self.generation, self.send != nil else { return }
                    let before = self.plan.entries
                    self.plan.replace(items, at: now)
                    if self.pending?.sign != nil && before != self.plan.entries { self.withdraw() }
                    self.save()
                    self.tick()
                }
            }
            // No delivery from a stale snapshot while a change is in flight.
            if fetching && pending == nil { return }
            let list = plan.today(at: now)
            if list != today { today = list }
        } else if pending == nil && mailDue == nil {
            timer?.invalidate()
            timer = nil
        }
        guard allowed else { withdraw(); return }
        if let p = pending {
            let stale = p.sign.map { !plan.stillCurrent($0, at: now) } ?? false
            // Boop's own words for it, owed or playing, keep it up a while
            // longer (one voice): a take at 8 s is never cut.
            let playing = p.owed || p.settled.map { now.timeIntervalSince($0) < 7 } == true
            let ended = p.seen.map { now.timeIntervalSince($0) >= (playing ? 20 : 9) } ?? (now.timeIntervalSince(p.offered) > 20)
            let superseded = p.seen == nil && !fetching && p.sign != nil && p.sign != plan.next(at: now, enabled: alerts.kinds, here: here)
            let interruptedMail = p.kind == "mail" && (!mail.enabled ||
                plan.next(at: now, enabled: alerts.kinds, here: here, briefing: false) != nil)
            if stale || ended || superseded || interruptedMail {
                withdraw()
                nextAt = now.addingTimeInterval(ended ? 2 : 0)
            } else if p.shown {
                send(p.payload)
            }
            return
        }
        guard now >= nextAt, now >= readyAt, !fetching else { return }
        guard now < refreshAt, let sign = plan.next(at: now, enabled: alerts.kinds, here: here) else {
            if mailDue != nil { showMail() }
            return
        }
        sequence += 1
        let p = Pending(token: sequence, kind: sign.kind.rawValue, heading: sign.heading, detail: sign.detail,
                        sign: sign, key: sign.key)
        offer(p) { sign.alert(at: now, addressed: $0) }
    }

    func seen(_ token: Int, open: Bool) {
        guard allowed, var p = pending, p.token == token, p.shown else { return }
        if p.seen == nil {
            p.seen = Date()
            if let sign = p.sign { plan.delivered(sign); save() }
            pending = p
        }
        if open {
            withdraw()
            nextAt = Date().addingTimeInterval(5)
            if p.kind == "mail" {
                if mail.enabled, let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.mail") {
                    NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration())
                }
            } else if let sign = p.sign {
                if sign.kind == .briefing { showToday?() }
                else { Self.open(sign.kind) }
            }
        }
    }

    static func open(_ kind: Kind) {
        let bundle = kind == .reminder ? "com.apple.reminders" : "com.apple.iCal"
        if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) {
            NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration())
        }
    }
}
