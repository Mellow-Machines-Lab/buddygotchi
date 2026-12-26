import Foundation

/// Messages and mail, as counts: a Dock badge rising (`new`, how many,
/// which the counts sum), never which app. Its reader (`BadgesReader`, in
/// the app) reads the badges of the apps in `apps` that run, and hands
/// them to `Watch`, which decides what to report. It asks for no
/// permission: the badge is what the Dock shows anyone. Its second
/// reader is your mail alert's, once you turn it on (Settings → Mail,
/// Calendar and Reminders): a new message in your mail app's inbox, the
/// moment it lands, asked about as its card is about to show and logged
/// as it shows (`mail_alert`), with no sender, subject or count. A burst of badges
/// just after it says nothing new (`NoticingRules.afterAlertMs`).
public enum BadgesSource: SignalSource {
    public static let name = "badges"

    public static let entries: [String: Signal.Entry] = [
        "mail": .once(.init(.arrived, .others, .small, "Mail arrived."), facts: ["new": .number], amount: "new"),
        "mail_alert": .once(.init(.alert, .you, .small, "Your alert showed: new mail."),
                            facts: Signal.Alert.addressed),
    ]

    /// The mail and message apps whose badges count, by bundle id. Modest
    /// on purpose, and only here: nothing keeps, logs or reports which.
    public static let apps: [String] = [
        "com.apple.mail", "com.apple.MobileSMS", "com.tinyspeck.slackmacgap", "com.microsoft.Outlook",
        "com.microsoft.teams2", "ru.keepcoder.Telegram", "org.telegram.desktop", "net.whatsapp.WhatsApp",
        "desktop.WhatsApp", "com.hnc.Discord", "com.readdle.SparkDesktop", "com.readdle.smartemail-Mac",
        "com.mimestream.Mimestream", "org.whispersystems.signal-desktop", "it.bloop.airmail2",
        "com.superhuman.electron", "io.canarymail.mac", "com.larksuite.larkApp",
    ]

    /// Each app's badge in what one `lsappinfo info -long -app <id> -app
    /// <id>…` prints, by its bundle id as `ids` has it: one block of
    /// sorted keys an app, so its `StatusLabel` comes after its
    /// `BundleIdentifierLowerCase`. An app with no block isn't running.
    public static func badges(_ info: String, of ids: [String]) -> [String: Int] {
        let byLower = Dictionary(ids.map { ($0.lowercased(), $0) }, uniquingKeysWith: { a, _ in a })
        let id = "\"BundleIdentifierLowerCase\"=\""
        var out: [String: Int] = [:], app: String?
        for line in info.split(separator: "\n") {
            if line.hasPrefix(id) {
                app = byLower[String(line.dropFirst(id.count).prefix { $0 != "\"" })]
                if let app { out[app] = 0 }
            } else if line.hasPrefix("\"StatusLabel\"="), let app {
                out[app] = badge(String(line))
            }
        }
        return out
    }

    /// The badge in what `lsappinfo info -long -app <id>` prints, as a
    /// number: its digits ("1,125" is 1125, "99+" is 99), a badge with no
    /// digit ("•") 1, and no badge 0.
    public static func badge(_ info: String) -> Int {
        guard let key = info.range(of: "\"StatusLabel\"={") else { return 0 }
        let rest = info[key.upperBound...]
        guard let open = rest.range(of: "\"label\"=\""), let close = rest[open.upperBound...].firstIndex(of: "\"")
        else { return 0 }
        let label = rest[open.upperBound..<close].trimmingCharacters(in: .whitespaces)
        let digits = label.compactMap(\.wholeNumberValue).prefix(9)
        if !digits.isEmpty { return digits.reduce(0) { $0 * 10 + $1 } }
        return label.isEmpty ? 0 : 1
    }

    /// What the reader saw, and a report when a badge rises. An app's
    /// first two looks only set where it starts from: an app shows no
    /// badge for a few seconds after it opens, so the badge it loads is
    /// nothing new. After that a rise is new messages, but one of more
    /// than `mostAtOnce` in one look is an app catching up (a chat app
    /// that reconnects), and only moves where it starts from. A fall is
    /// you reading, and says nothing. An app that quits is forgotten.
    public struct Watch: Sendable {
        public static let mostAtOnce = 30

        /// Each running app's last badge, and how many looks in a row it
        /// was seen, by its bundle id; kept here only.
        var last: [String: (badge: Int, looks: Int)] = [:]

        public init() {}

        /// The report for a look at the badges of the apps running now, by
        /// bundle id: `mail` with the sum of the rises as `new`, or none.
        public mutating func reports(_ badges: [String: Int]) -> [Signal.Report] {
            var new = 0, next: [String: (badge: Int, looks: Int)] = [:]
            for (app, badge) in badges {
                let before = last[app]
                if let before, before.looks >= 2, badge > before.badge, badge - before.badge <= Self.mostAtOnce {
                    new += badge - before.badge
                }
                next[app] = (badge, (before?.looks ?? 0) + 1)
            }
            last = next
            return new > 0 ? [Signal.Report("mail", facts: ["new": .int(Int64(new))])!] : []
        }
    }
}
