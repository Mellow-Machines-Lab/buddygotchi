import Foundation
import MellowHarness

/// The app in front, by its category only, never its name: a condition
/// per category (`app`), and your work kept up (`focus`). Its reader
/// (`FrontAppReader`, in the app) knows the category in front, and hands
/// it with each tick's look at you (`MacNow`) to `Watch`, which decides
/// what to report; the app's bundle id goes only into
/// `category(bundle:declared:)`, and nothing keeps it.
public enum FrontAppSource: SignalSource {
    public static let name = "front_app"

    /// Which group a category is in. The group sets its labels, and
    /// everything that goes by work or a distraction goes by it: your
    /// work opens `focus`; a distraction's start is a distraction (`again`,
    /// `late`, the feelings); the rest just started. `work` is also
    /// focus's category once it spans more than one kind of your work
    /// (`reading`).
    public enum Group: String, Sendable {
        case work, distraction, neither
    }

    /// A category: the words a sentence says it in, and its group.
    public struct Kind: Sendable {
        public let words: String
        public let group: Group
    }

    /// The categories reported. Any other app is `other`, which is no
    /// condition: it ends the one open.
    public static let kinds: [String: Kind] = [
        "code": Kind(words: "code", group: .work),
        "terminal": Kind(words: "the terminal", group: .work),
        // Notes and documents, slides included.
        "writing": Kind(words: "writing", group: .work),
        // Drawing, layout, 3D and editing a film.
        "design": Kind(words: "design", group: .work),
        // Spreadsheets.
        "numbers": Kind(words: "numbers", group: .work),
        // Claude, Codex, ChatGPT: where you work with an AI.
        "agents": Kind(words: "your agents", group: .work),
        "video": Kind(words: "a video", group: .distraction),
        "social": Kind(words: "something social", group: .distraction),
        "game": Kind(words: "a game", group: .distraction),
        "photos": Kind(words: "photos", group: .neither),
        // Listening or making it: a fact's value, never the `music` report.
        "music": Kind(words: "music", group: .neither),
        "chat": Kind(words: "a chat", group: .neither),
        // A video-call app open, not the call itself (`on_call` is that).
        "meeting": Kind(words: "a call app", group: .neither),
        "mail": Kind(words: "your mail", group: .neither),
        "calendar": Kind(words: "your calendar", group: .neither),
        "learning": Kind(words: "learning", group: .neither),
        // Whatever the tab: work, a feed or a film, Boop can't tell.
        "browser": Kind(words: "a browser", group: .neither),
    ]

    /// The categories, each as a sentence says it.
    public static let categories = kinds.mapValues(\.words)

    /// The category of any other app.
    public static let other = "other"

    /// The categories that are your work.
    public static let work = Set(kinds.filter { $0.value.group == .work }.keys)

    /// The categories that are a distraction: a film, a feed or a game.
    /// The others just started. All are about you: your work started
    /// is `focus`, once it's kept up, and one sit-down is one start.
    static let distractions = Set(kinds.filter { $0.value.group == .distraction }.keys)

    public static let entries: [String: Signal.Entry] = [
        // Its `now` is focus's: the app in front alone isn't how things stand.
        "app": .condition(start: .init(.started, .you, .small, "You switched to {category}.", distractionIf: distractions),
                          end: .init(.ended, .you, .small, "You left {category}."),
                          longestMs: 8 * Signal.hourMs, facts: ["category": .one(of: categories)]),
        // Your work kept up as your main thing, a short look elsewhere
        // included: one focus whichever of your work is in front, its
        // category the one that opened it (read as your work as a whole
        // once it spans more kinds: `reading`), and counted as one thing.
        "focus": .condition(start: .init(.started, .work, .small, "You settled into {category}."),
                            end: .init(.ended, .work, .small, "You came up from {category}."),
                            longestMs: 12 * Signal.hourMs,
                            facts: ["category": .one(of: focusCategories, counts: false)]),
    ]

    /// Focus's categories: your work's, and your work as a whole.
    static let focusCategories = categories.filter { work.contains($0.key) }.merging([Group.work.rawValue: "your work"]) { $1 }

    /// The open conditions `open` as they read, by the `signals` logged:
    /// focus says the kind of your work that opened it until another kind
    /// came in front since (an `app` start), and from then your work as a
    /// whole (`Group.work`), so a line about one kind ("deep in the code
    /// today") no longer fits it. Worked out when read, never written: the
    /// log keeps the category that opened it.
    public static func reading(_ open: [String: OpenConditions.Open], signals: [Event]) -> [String: OpenConditions.Open] {
        guard var focus = open["focus"], let opened = focus.facts["category"]?.string else { return open }
        for e in signals.reversed() {
            guard e.at >= focus.since else { break }
            guard e.type == .signal, e.specificType == "app", e.phase == .start, let category = e["category"]?.string,
                  category != opened, work.contains(category) else { continue }
            var out = open
            focus.facts["category"] = .string(Group.work.rawValue)
            out["focus"] = focus
            return out
        }
        return open
    }

    // MARK: The category

    /// The category of an app, by its bundle id in `known` or `prefixes`,
    /// else by the category it declares in its Info.plist
    /// (`LSApplicationCategoryType`, `declared`); `other` for any other.
    /// A browser is `browser` whatever its tab shows: Boop never reads a
    /// tab, a URL or a window's title.
    public static func category(bundle: String?, declared: String? = nil) -> String {
        if let bundle {
            if let c = known[bundle] { return c }
            if let c = prefixes.first(where: { bundle.hasPrefix($0.key) })?.value { return c }
        }
        guard let declared else { return other }
        if declared.hasPrefix("public.app-category.") && declared.hasSuffix("-games") { return "game" }
        return declaredKinds[declared] ?? other
    }

    /// Well-known apps by bundle id, before what they declare. Only ids
    /// known for sure; an app not here goes by what it declares.
    static let known: [String: String] = [
        // Code: editors and IDEs.
        "com.apple.dt.Xcode": "code", "com.microsoft.VSCode": "code", "com.microsoft.VSCodeInsiders": "code",
        "com.todesktop.230313mzl4w4u92": "code", "dev.zed.Zed": "code", "dev.zed.Zed-Preview": "code",
        "com.sublimetext.4": "code", "com.panic.Nova": "code", "com.apple.ScriptEditor2": "code",
        // Terminals.
        "com.apple.Terminal": "terminal", "com.googlecode.iterm2": "terminal", "com.mitchellh.ghostty": "terminal",
        "dev.warp.Warp-Stable": "terminal", "net.kovidgoyal.kitty": "terminal", "org.alacritty": "terminal",
        "com.github.wez.wezterm": "terminal",
        // Writing: documents, notes and slides.
        "com.apple.iWork.Pages": "writing", "com.microsoft.Word": "writing", "com.apple.Notes": "writing",
        "md.obsidian": "writing", "net.shinyfrog.bear": "writing", "pro.writer.mac": "writing",
        "com.ulyssesapp.mac": "writing", "com.literatureandlatte.scrivener3": "writing", "com.apple.TextEdit": "writing",
        "com.apple.Stickies": "writing", "com.apple.journal": "writing",
        "notion.id": "writing", "com.apple.iWork.Keynote": "writing", "com.microsoft.Powerpoint": "writing",
        // Design: drawing, layout, 3D, and editing a film (which declares
        // itself video).
        "com.figma.Desktop": "design", "com.bohemiancoding.sketch3": "design", "com.canva.CanvaDesktop": "design",
        "com.adobe.Photoshop": "design", "com.adobe.illustrator": "design", "com.adobe.InDesign": "design",
        "com.pixelmatorteam.pixelmator.x": "design", "org.blenderfoundation.blender": "design", "com.apple.freeform": "design",
        "org.openscad.OpenSCAD": "design", "com.apple.FinalCut": "design", "com.apple.iMovieApp": "design", "com.apple.motionapp": "design",
        // Numbers: spreadsheets.
        "com.apple.iWork.Numbers": "numbers", "com.microsoft.Excel": "numbers",
        // Video: films and shows.
        "com.apple.TV": "video", "com.colliderli.iina": "video", "org.videolan.vlc": "video",
        "com.apple.QuickTimePlayerX": "video", "com.firecore.infuse": "video",
        // Social: feeds and their clients.
        "com.atebits.Tweetie2": "social", "com.tapbots.Tweetbot3Mac": "social", "maccatalyst.com.atebits.Tweetie2": "social",
        // Games.
        "com.valvesoftware.steam": "game", "com.apple.games": "game", "com.epicgames.EpicGamesLauncher": "game",
        "com.blizzard.worldofwarcraft": "game",
        // Photos.
        "com.apple.Photos": "photos", "com.apple.PhotoBooth": "photos", "com.apple.Image_Capture": "photos",
        // Music: listening and making it.
        "com.apple.Music": "music", "com.spotify.client": "music", "com.apple.podcasts": "music",
        "com.apple.logic10": "music", "com.apple.garageband10": "music", "com.apple.mainstage3": "music",
        // Chat: Discord is mostly chat.
        "com.apple.MobileSMS": "chat", "com.tinyspeck.slackmacgap": "chat", "com.hnc.Discord": "chat",
        "net.whatsapp.WhatsApp": "chat", "ru.keepcoder.Telegram": "chat", "com.tdesktop.Telegram": "chat",
        "org.whispersystems.signal-desktop": "chat", "com.larksuite.larkApp": "chat",
        // Meeting: video-call apps (FaceTime declares itself social).
        "us.zoom.xos": "meeting", "com.microsoft.teams2": "meeting", "com.microsoft.teams": "meeting",
        "com.apple.FaceTime": "meeting", "Cisco-Systems.Spark": "meeting",
        // Mail.
        "com.apple.mail": "mail", "com.microsoft.Outlook": "mail", "com.readdle.SparkDesktop": "mail",
        "com.readdle.smartemail-Mac": "mail", "com.mimestream.Mimestream": "mail", "it.bloop.airmail2": "mail",
        // Calendar.
        "com.apple.iCal": "calendar", "com.flexibits.fantastical2.mac": "calendar", "com.cron.electron": "calendar",
        // Learning.
        "net.ankiweb.dtop": "learning",
        // Agents, which may declare themselves developer tools.
        "com.anthropic.claudefordesktop": "agents", "com.openai.codex": "agents", "com.openai.chat": "agents",
        "ai.perplexity.mac": "agents",
        // Browsers.
        "com.apple.Safari": "browser", "com.apple.SafariTechnologyPreview": "browser", "com.google.Chrome": "browser",
        "org.mozilla.firefox": "browser", "company.thebrowser.Browser": "browser", "company.thebrowser.dia": "browser",
        "com.brave.Browser": "browser", "com.microsoft.edgemac": "browser", "com.vivaldi.Vivaldi": "browser",
        "com.operasoftware.Opera": "browser",
        // A password manager that calls itself a developer tool.
        "com.1password.1password": "other",
    ]

    /// Bundle id prefixes for families of apps and ids with a version in them.
    static let prefixes: [String: String] = [
        "com.jetbrains.": "code", "com.google.android.studio": "code",
        "com.seriflabs.affinity": "design", "com.adobe.PremierePro": "design", "com.adobe.AfterEffects": "design",
        "com.blackmagic-design.DaVinciResolve": "design",
        "com.adobe.LightroomClassic": "photos", "com.adobe.lightroom": "photos", "com.captureone.": "photos",
        "com.ableton.live": "music",
    ]

    /// The categories apps declare (`LSApplicationCategoryType`) that
    /// say one of Boop's; every game category (`…-games`) is a game.
    /// Productivity, business, utilities and entertainment say too little,
    /// and so do video (film editors declare it too), finance (a bank or a
    /// wallet as much as a spreadsheet), and social networking, which
    /// messengers declare: it says chat, and only the table says a feed.
    static let declaredKinds: [String: String] = [
        "public.app-category.developer-tools": "code", "public.app-category.games": "game",
        "public.app-category.social-networking": "chat",
        "public.app-category.photography": "photos", "public.app-category.graphics-design": "design",
        "public.app-category.music": "music", "public.app-category.education": "learning",
    ]

    // MARK: The watch

    /// What the reader saw, and the reports as it changes, at each look:
    /// the app in front's category, and you at the Mac (`MacNow`). A
    /// category counts once it has been in front `holdMs` (a flick through
    /// apps is nothing): the `app` in front ends and the new one starts,
    /// unless it's `other`, which starts nothing. Your work (`work`) once
    /// it counts opens `focus` if none is open, which any of your work in
    /// front keeps, and a look elsewhere shorter than `awayMs` too;
    /// `awayMs` away from all of your work ends it, and so do `awayMs` with no key or mouse, which end your work's
    /// `app` too (it starts again at your next key). Boop not seeing you
    /// (the screen locked, the Mac asleep) ends both as `unseen`, with no
    /// length, and the category in front counts again only once it has
    /// held. What's in front at the first look was there before Boop
    /// looked: its start is `unseen` too.
    public struct Watch: Sendable {
        public static let holdMs: Int64 = 30_000, awayMs: Int64 = 5 * 60_000

        /// The category in front, since when, and whether it was in front
        /// before the first look.
        var front: String?
        var frontSince: Int64 = 0
        var frontUnseen = false
        /// The `app` open, and the `focus` open with when your work was
        /// last in front.
        var app: String?
        var focus: String?
        var focusSeen: Int64 = 0
        var looked = false

        public init() {}

        /// The reports for a look at `category` in front, at `mac`, in order.
        public mutating func reports(_ category: String, _ mac: MacNow) -> [Signal.Report] {
            let first = !looked
            looked = true
            if let why = mac.whyUnseen {
                front = nil
                return endFocus(why) + endApp(why)
            }
            let idle = mac.idleMs >= Self.awayMs
            var out: [Signal.Report] = []
            if idle {
                out += endFocus()
                if let app, FrontAppSource.work.contains(app) { out += endApp() }
            }
            if front != category {
                front = category
                frontSince = mac.at
                frontUnseen = first
            }
            if mac.at - frontSince >= Self.holdMs {
                if let app, app != category { out += endApp() }
                if app == nil, category != FrontAppSource.other, !(idle && FrontAppSource.work.contains(category)) {
                    app = category
                    out.append(report("app", .start, category, unseen: frontUnseen ? "first look" : nil))
                }
            }
            if focus != nil {
                if FrontAppSource.work.contains(category) {
                    focusSeen = mac.at
                } else if mac.at - focusSeen >= Self.awayMs {
                    out += endFocus()
                }
            }
            if focus == nil, let app, app == category, FrontAppSource.work.contains(app), !idle {
                focus = app
                focusSeen = mac.at
                out.append(report("focus", .start, app, unseen: frontUnseen ? "first look" : nil))
            }
            // Whatever starts from here on, Boop saw.
            if app != nil { frontUnseen = false }
            return out
        }

        private func report(_ name: String, _ phase: Event.Phase, _ category: String, unseen: String?) -> Signal.Report {
            Signal.Report(name, phase: phase, facts: Signal.unseen(unseen).merging(["category": .string(category)]) { a, _ in a })!
        }

        private mutating func endApp(_ unseen: String? = nil) -> [Signal.Report] {
            guard let was = app else { return [] }
            app = nil
            return [report("app", .end, was, unseen: unseen)]
        }

        private mutating func endFocus(_ unseen: String? = nil) -> [Signal.Report] {
            guard let was = focus else { return [] }
            focus = nil
            return [report("focus", .end, was, unseen: unseen)]
        }
    }
}
