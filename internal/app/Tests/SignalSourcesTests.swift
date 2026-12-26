import Foundation
import MellowHarness
import XCTest
@testable import BoopDevKit
@testable import BoopKit

/// The sources that read the Mac: the app in front by its category, with
/// your work kept up (`FrontAppSource`), and the work stretch and the
/// break after a long one (`StretchSource`). Their readers only hand
/// looks to these watches, so the watches are what's tested.
final class SignalSourcesTests: XCTestCase {

    // MARK: The app in front

    /// A few apps by bundle id for each category, families by prefix,
    /// the category an app declares, and `other` for the rest.
    func testTheCategoryTable() {
        let c = FrontAppSource.category
        let want: [String: [String]] = [
            "code": ["com.apple.dt.Xcode", "com.microsoft.VSCode", "com.jetbrains.intellij", "com.google.android.studio"],
            "terminal": ["com.mitchellh.ghostty", "com.apple.Terminal", "com.googlecode.iterm2"],
            "writing": ["md.obsidian", "com.apple.Notes", "com.apple.iWork.Pages", "com.apple.iWork.Keynote", "notion.id"],
            "design": ["com.figma.Desktop", "com.canva.CanvaDesktop", "com.bohemiancoding.sketch3", "com.seriflabs.affinitydesigner2",
                       "com.adobe.Photoshop", "com.apple.FinalCut", "com.adobe.PremierePro.24", "com.apple.motionapp",
                       "com.blackmagic-design.DaVinciResolve", "com.blackmagic-design.DaVinciResolveLite"],
            "numbers": ["com.apple.iWork.Numbers", "com.microsoft.Excel"],
            "video": ["com.colliderli.iina", "com.apple.TV", "org.videolan.vlc"],
            "social": ["com.atebits.Tweetie2", "com.tapbots.Tweetbot3Mac"],
            "game": ["com.valvesoftware.steam", "com.apple.games"],
            "photos": ["com.apple.Photos", "com.adobe.LightroomClassicCC7", "com.adobe.lightroomCC"],
            "music": ["com.spotify.client", "com.apple.Music", "com.apple.logic10", "com.ableton.live12"],
            "chat": ["com.apple.MobileSMS", "com.tinyspeck.slackmacgap", "com.hnc.Discord", "net.whatsapp.WhatsApp",
                     "com.tdesktop.Telegram", "com.larksuite.larkApp"],
            "meeting": ["us.zoom.xos", "com.microsoft.teams2", "com.apple.FaceTime"],
            "mail": ["com.apple.mail", "com.microsoft.Outlook", "com.mimestream.Mimestream"],
            "calendar": ["com.apple.iCal", "com.flexibits.fantastical2.mac", "com.cron.electron"],
            "learning": ["net.ankiweb.dtop"],
            "agents": ["com.anthropic.claudefordesktop", "com.openai.codex", "com.openai.chat"],
            "browser": ["com.apple.Safari", "com.google.Chrome", "org.mozilla.firefox", "company.thebrowser.Browser"],
        ]
        XCTAssertEqual(Set(want.keys), Set(FrontAppSource.kinds.keys))
        for (category, bundles) in want {
            for bundle in bundles { XCTAssertEqual(c(bundle, nil), category, bundle) }
        }
        // The table first, before what the app declares.
        XCTAssertEqual(c("com.apple.MobileSMS", "public.app-category.social-networking"), "chat")
        XCTAssertEqual(c("com.apple.FaceTime", "public.app-category.social-networking"), "meeting")
        XCTAssertEqual(c("com.apple.FinalCut", "public.app-category.video"), "design", "editing a film is work")
        XCTAssertEqual(c("com.blackmagic-design.DaVinciResolve", "public.app-category.video"), "design")
        XCTAssertEqual(c("com.colliderli.iina", "public.app-category.video"), "video", "a player by the table")
        XCTAssertEqual(c("com.1password.1password", "public.app-category.developer-tools"), "other")
        XCTAssertEqual(c("com.anthropic.claudefordesktop", "public.app-category.developer-tools"), "agents", "not code")
        XCTAssertEqual(c("com.apple.Safari", "public.app-category.productivity"), "browser", "whatever the tab")
        XCTAssertEqual(c("com.apple.Safari", "public.app-category.games"), "browser", "the table first")
        // Then what it declares.
        let declared: [String: String] = [
            "developer-tools": "code", "games": "game", "board-games": "game", "video": "other",
            "social-networking": "chat", "photography": "photos", "graphics-design": "design", "music": "music",
            "education": "learning", "finance": "other",
            "entertainment": "other", "productivity": "other", "business": "other", "utilities": "other",
        ]
        for (kind, category) in declared {
            XCTAssertEqual(c("com.example.app", "public.app-category.\(kind)"), category, kind)
        }
        XCTAssertEqual(c(nil, nil), "other")
        for category in Set(FrontAppSource.known.values).union(FrontAppSource.prefixes.values).union(FrontAppSource.declaredKinds.values)
        where category != FrontAppSource.other {
            XCTAssertNotNil(FrontAppSource.categories[category], category)
        }
        XCTAssertNil(FrontAppSource.categories[FrontAppSource.other], "other is no condition")
    }

    func look(_ category: String, at: Int64, idle: Int64 = 0, locked: Bool = false, asleep: Bool = false) -> (String, MacNow) {
        (category, MacNow(at: at, idleMs: idle, locked: locked, asleep: asleep))
    }

    /// The reports as "name phase facts", for short asserts: "app start
    /// social", and last "unseen" for one Boop didn't see.
    func said(_ reports: [Signal.Report]) -> [String] {
        reports.map { r in
            let facts = r.facts.filter { $0.key != Signal.unseenFact }.sorted { $0.key < $1.key }
                .compactMap { $0.value.string ?? $0.value.int.map(String.init) }
            let unseen = r.facts[Signal.unseenFact] == nil ? [] : ["unseen"]
            return ([r.name, r.phase?.rawValue].compactMap { $0 } + facts + unseen).joined(separator: " ")
        }
    }

    /// A watch that has looked once, a second before `t0`, at something
    /// else: what comes after, it sees begin.
    func watch() -> FrontAppSource.Watch {
        var w = FrontAppSource.Watch()
        XCTAssertEqual(said(w.reports(look(FrontAppSource.other, at: t0 - second))), [])
        return w
    }

    /// Looks every `every` from `from` to `to`, at `category`, as the reader does.
    func run(_ w: inout FrontAppSource.Watch, _ category: String, from: Int64, to: Int64, every: Int64 = 5 * second,
             idle: Int64 = 0) -> [String] {
        stride(from: from, to: to, by: Int(every)).flatMap { said(w.reports(look(category, at: $0, idle: idle))) }
    }

    /// A category counts once it has been in front 30 s: a flick through
    /// apps says nothing, and a switch ends the old one as the new one starts.
    func testACategoryCountsAfter30Seconds() {
        var w = watch()
        XCTAssertEqual(run(&w, "social", from: t0, to: t0 + 29 * second, every: second), [])
        XCTAssertEqual(said(w.reports(look("social", at: t0 + 30 * second))), ["app start social"])
        XCTAssertEqual(run(&w, "video", from: t0 + 31 * second, to: t0 + 50 * second), [], "a flick")
        XCTAssertEqual(run(&w, "social", from: t0 + 50 * second, to: t0 + 2 * minute), [], "back before it counted")
        XCTAssertEqual(run(&w, "game", from: t0 + 2 * minute, to: t0 + 3 * minute), ["app end social", "app start game"])
    }

    /// Something else in front starts nothing: it ends the app open.
    func testOtherEndsTheAppAndStartsNothing() {
        var w = watch()
        XCTAssertEqual(run(&w, "video", from: t0, to: t0 + minute), ["app start video"])
        XCTAssertEqual(run(&w, FrontAppSource.other, from: t0 + minute, to: t0 + 3 * minute), ["app end video"])
        XCTAssertEqual(run(&w, "video", from: t0 + 3 * minute, to: t0 + 4 * minute), ["app start video"])
    }

    /// What's in front at the first look was there before Boop looked:
    /// its app and focus start `unseen`, and what comes after is seen.
    func testTheFirstLookIsUnseen() {
        var w = FrontAppSource.Watch()
        XCTAssertEqual(run(&w, "code", from: t0, to: t0 + minute), ["app start code unseen", "focus start code unseen"])
        XCTAssertEqual(run(&w, "game", from: t0 + minute, to: t0 + 2 * minute), ["app end code", "app start game"])
        var other = FrontAppSource.Watch()
        XCTAssertEqual(run(&other, FrontAppSource.other, from: t0, to: t0 + minute), [])
        XCTAssertEqual(run(&other, "game", from: t0 + minute, to: t0 + 2 * minute), ["app start game"])
    }

    /// Each category's labels, by its group: a film, a feed or a game is
    /// a distraction about you; the rest, your work included, just started,
    /// about you (your work is focus's). An end is about whom its start
    /// was. All small. Focus takes your work's categories only.
    func testTheLabelsPerCategory() throws {
        let groups: [FrontAppSource.Group: Set<String>] = [
            .work: ["code", "terminal", "writing", "design", "numbers", "agents"],
            .distraction: ["video", "social", "game"],
            .neither: ["photos", "music", "chat", "meeting", "mail", "calendar", "learning", "browser"],
        ]
        XCTAssertEqual(groups.values.reduce(Set()) { $0.union($1) }, Set(FrontAppSource.kinds.keys))
        for (group, categories) in groups {
            for category in categories {
                XCTAssertEqual(FrontAppSource.kinds[category]?.group, group, category)
                let sort: Signal.Sort = group == .distraction ? .distraction : .started
                let start = try XCTUnwrap(Signal.Report("app", phase: .start, facts: ["category": .string(category)]))
                XCTAssertEqual(start.labels, Signal.Labels(sort, .you, .small), category)
                let end = try XCTUnwrap(Signal.Report("app", phase: .end, facts: ["category": .string(category)]))
                XCTAssertEqual(end.labels, Signal.Labels(.ended, .you, .small), category)
                // And through the event, as the view and the brain read it.
                XCTAssertEqual(Signal.Report(start.event(at: t0))?.labels, start.labels, category)
                // Focus only for your work.
                let focus = Signal.Report("focus", phase: .start, facts: ["category": .string(category)])?.allowedFacts["category"]
                XCTAssertEqual(focus != nil, group == .work, category)
            }
        }
        XCTAssertEqual(FrontAppSource.work, groups[.work])
        for phase in [Event.Phase.start, .end] {
            let focus = try XCTUnwrap(Signal.Report("focus", phase: phase, facts: ["category": "writing"]))
            XCTAssertEqual(focus.labels, Signal.Labels(phase == .start ? .started : .ended, .work, .small))
        }
        // A sentence for each, as the view says it.
        for (category, words) in FrontAppSource.categories {
            let start = try XCTUnwrap(Signal.Report("app", phase: .start, facts: ["category": .string(category)]))
            XCTAssertEqual(EventLine.sentence(start), "You switched to \(words).", category)
        }
        // A dev line takes the same labels for its facts.
        let dev = try XCTUnwrap(Runtime.report(["name": "app", "phase": "start", "facts": ["category": "social"]]))
        XCTAssertEqual(dev.labels, Signal.Labels(.distraction, .you, .small))
    }

    /// The other work categories open focus as code does; the rest don't.
    func testFocusOpensForEveryWorkCategory() {
        for category in FrontAppSource.kinds.keys.sorted() {
            var w = watch()
            let want = FrontAppSource.work.contains(category)
                ? ["app start \(category)", "focus start \(category)"] : ["app start \(category)"]
            XCTAssertEqual(run(&w, category, from: t0, to: t0 + 40 * second), want, category)
        }
    }

    /// Focus opens once code or writing counts, survives a look elsewhere
    /// of 3 minutes, and ends 5 minutes away from its category.
    func testFocusSurvivesAShortLookElsewhere() {
        var w = watch()
        var at = t0
        XCTAssertEqual(run(&w, "code", from: at, to: at + 40 * second), ["app start code", "focus start code"])
        at += 20 * minute
        XCTAssertEqual(run(&w, "code", from: t0 + 40 * second, to: at), [])
        XCTAssertEqual(run(&w, "social", from: at, to: at + 3 * minute), ["app end code", "app start social"])
        at += 3 * minute
        XCTAssertEqual(run(&w, "code", from: at, to: at + minute), ["app end social", "app start code"], "focus kept")
        at += minute
        XCTAssertEqual(run(&w, "video", from: at, to: at + 5 * minute + 10 * second),
                       ["app end code", "app start video", "focus end code"])
    }

    /// Focus goes by your work, not one category: code, then the terminal,
    /// then code again, then writing is one focus, which ends 5 minutes
    /// away from all of your work, saying the kind that opened it.
    func testFocusIsOneAcrossYourWork() {
        var w = watch()
        var at = t0
        XCTAssertEqual(run(&w, "code", from: at, to: at + 40 * second), ["app start code", "focus start code"])
        at += 40 * second
        XCTAssertEqual(run(&w, "terminal", from: at, to: at + 10 * minute), ["app end code", "app start terminal"])
        at += 10 * minute
        XCTAssertEqual(run(&w, "code", from: at, to: at + 10 * minute), ["app end terminal", "app start code"])
        at += 10 * minute
        XCTAssertEqual(run(&w, "writing", from: at, to: at + 10 * minute), ["app end code", "app start writing"], "still one focus")
        at += 10 * minute
        XCTAssertEqual(run(&w, "video", from: at, to: at + 5 * minute + 10 * second),
                       ["app end writing", "app start video", "focus end code"])
    }

    /// Code, then an hour of writing: focus is open since the code, and
    /// as it reads (`FrontAppSource.reading`) it's your work as a whole,
    /// so at its hour only the line about any work fits, never "deep in
    /// the code today", and the Now row says your work. Code alone, or
    /// another app that isn't your work, leaves it code.
    func testFocusAcrossKindsTakesTheUntaggedLine() throws {
        var w = watch()
        var open = OpenConditions()
        let log = Transcript.log(time: utc)
        func take(_ category: String, from: Int64, to: Int64) {
            for look in stride(from: from, to: to, by: Int(5 * second)) {
                for r in w.reports(self.look(category, at: look)) {
                    if let kept = open.take(r, at: look) { _ = log.append(kept.event(at: look), now: look) }
                }
            }
        }
        func reading() throws -> OpenConditions.Open {
            try XCTUnwrap(FrontAppSource.reading(open.open, signals: log.view(now: t0 + 2 * 60 * minute).signals())["focus"])
        }
        var at = t0
        take("code", from: at, to: at + 40 * second)
        at += 40 * second
        take("chat", from: at, to: at + 2 * minute)
        at += 2 * minute
        let alone = try reading()
        XCTAssertEqual(alone.facts["category"], "code", "no other kind of your work yet")
        take("writing", from: at, to: at + 60 * minute)
        let logged = log.view(now: at + 60 * minute).signals().filter { $0.specificType == "focus" }.map { $0["category"]?.string }
        XCTAssertEqual(logged, ["code"], "one start, as it opened")
        XCTAssertEqual(open.open["focus"]?.facts["category"], "code", "the open condition keeps it too")
        let focus = try reading()
        XCTAssertEqual(focus.facts["category"], .string(FrontAppSource.Group.work.rawValue))
        XCTAssertEqual(focus.since, t0 + 30 * second)
        let file = CharacterPackTests.repo.appendingPathComponent("characters/boop/steering/sign-lines/everyday.md")
        let pack = TaggedLine.parse(try String(contentsOf: file, encoding: .utf8))
        let seen = NoticingRules.Seen(.open(since: focus.since), name: "focus", phase: .start, labels: try XCTUnwrap(focus.labels(of: "focus")),
                                  facts: focus.facts, at: focus.since + 61 * minute)
        let lines = NoticingRules.lines(pack, seen, .long, n: nil, used: [])
        XCTAssertFalse(lines.isEmpty)
        for line in lines { XCTAssertEqual(pack.first { $0.text == line.row }?.tags, [NoticingRules.fact, "focus", "long"], line.row) }
        let start = try XCTUnwrap(Signal.Report("focus", phase: .start, facts: focus.facts))
        XCTAssertEqual(EventLine.sentence(start), "You settled into your work.")
    }

    /// Five minutes with no key or mouse ends focus and your work's app,
    /// which start again at your next key; a film watched with no key
    /// goes on. A lock ends both, unseen, and the app counts again only
    /// once it has held; so does the Mac asleep.
    func testAwayEndsFocusAndALockEndsBoth() {
        var w = watch()
        _ = run(&w, "writing", from: t0, to: t0 + minute)
        let idle = stride(from: t0 + minute, through: t0 + 7 * minute, by: Int(5 * second)).flatMap { at in
            said(w.reports(look("writing", at: at, idle: at - t0 - minute)))
        }
        XCTAssertEqual(idle, ["focus end writing", "app end writing"], "no start while idle")
        XCTAssertEqual(said(w.reports(look("writing", at: t0 + 7 * minute + 5 * second))), ["app start writing", "focus start writing"],
                       "back")
        XCTAssertEqual(said(w.reports(look("writing", at: t0 + 7 * minute + 10 * second, locked: true))),
                       ["focus end writing unseen", "app end writing unseen"])
        XCTAssertEqual(run(&w, "writing", from: t0 + 8 * minute, to: t0 + 8 * minute + 30 * second), [], "holds again")
        XCTAssertEqual(said(w.reports(look("writing", at: t0 + 8 * minute + 30 * second))), ["app start writing", "focus start writing"])
        XCTAssertEqual(said(w.reports(look("writing", at: t0 + 30 * minute, asleep: true))),
                       ["focus end writing unseen", "app end writing unseen"], "it slept")
        XCTAssertEqual(said(w.reports(look("writing", at: t0 + 90 * minute))), [], "awake: it holds again")
        var film = watch()
        _ = run(&film, "video", from: t0, to: t0 + minute)
        XCTAssertEqual(run(&film, "video", from: t0 + minute, to: t0 + 20 * minute, idle: 10 * minute), [], "a film goes on")
    }

    /// No app's name, bundle id, title or URL reaches an event, whatever
    /// a reader is handed: only the category.
    func testNoAppNameInAnyEvent() throws {
        var w = watch()
        var reports: [Signal.Report] = []
        for at in stride(from: t0, to: t0 + 10 * minute, by: Int(5 * second)) {
            let bundle = at < t0 + 5 * minute ? "com.apple.dt.Xcode" : "com.hnc.Discord"
            reports += w.reports(look(FrontAppSource.category(bundle: bundle), at: at))
        }
        var leaky = try XCTUnwrap(Signal.Report("app", phase: .start, facts: ["category": "code"]))
        leaky.facts["app"] = "Xcode"
        leaky.facts["bundle"] = "com.apple.dt.Xcode"
        leaky.facts["title"] = "secret.swift"
        leaky.facts["url"] = "https://example.com"
        reports.append(leaky)
        XCTAssertFalse(reports.isEmpty)
        for (i, r) in reports.enumerated() {
            let json = r.event(at: t0 + Int64(i)).jsonLine
            for leak in ["Xcode", "Discord", "com.", "secret", "http"] {
                XCTAssertFalse(json.contains(leak), "\(leak) in \(json)")
            }
        }
    }

    // MARK: The work stretch

    /// Looks every 15 s from `from` to `to`, the idle time growing from
    /// `idleFrom` when given.
    func stretch(_ w: inout StretchSource.Watch, from: Int64, to: Int64, idleFrom: Int64? = nil, locked: Bool = false) -> [String] {
        stride(from: from, to: to, by: Int(15 * second)).flatMap { at in
            said(w.reports(MacNow(at: at, idleMs: idleFrom.map { at - $0 } ?? 0, locked: locked)))
        }
    }

    /// A stretch opens at the first activity and stays open while you
    /// come back within 5 minutes; a real break ends it. A short one
    /// says no break; a long one opens a break, which ends when you're
    /// back, after a long one.
    func testTheStretchAndTheBreak() {
        var w = StretchSource.Watch()
        XCTAssertEqual(stretch(&w, from: t0, to: t0 + 20 * minute), ["stretch start unseen"], "under way before Boop looked")
        XCTAssertEqual(stretch(&w, from: t0 + 20 * minute, to: t0 + 24 * minute, idleFrom: t0 + 20 * minute), [], "4 min is no break")
        XCTAssertEqual(stretch(&w, from: t0 + 24 * minute, to: t0 + 30 * minute), [])
        XCTAssertEqual(stretch(&w, from: t0 + 30 * minute, to: t0 + 36 * minute, idleFrom: t0 + 30 * minute), ["stretch end"],
                       "a short stretch: no break")
        XCTAssertEqual(stretch(&w, from: t0 + 40 * minute, to: t0 + 41 * minute), ["stretch start"])
        XCTAssertEqual(stretch(&w, from: t0 + 41 * minute, to: t0 + 101 * minute), [])
        XCTAssertEqual(stretch(&w, from: t0 + 101 * minute, to: t0 + 102 * minute, locked: true), ["stretch end unseen", "break start"],
                       "an hour up to the lock")
        XCTAssertEqual(stretch(&w, from: t0 + 110 * minute, to: t0 + 111 * minute), ["break end", "stretch start"])
    }

    /// The stretch's length runs to your last key or mouse, not to when
    /// the idle time says it ended; and the Mac asleep is a break, whose
    /// stretch's end Boop didn't see, up to the last key it saw.
    func testTheStretchEndsAtYourLastInput() {
        var w = StretchSource.Watch()
        _ = stretch(&w, from: t0, to: t0 + 57 * minute)
        XCTAssertEqual(stretch(&w, from: t0 + 57 * minute, to: t0 + 63 * minute, idleFrom: t0 + 57 * minute), ["stretch end"],
                       "57 minutes of work, then 5 idle: not an hour")
        var slept = StretchSource.Watch()
        _ = stretch(&slept, from: t0, to: t0 + 61 * minute)
        XCTAssertEqual(said(slept.reports(MacNow(at: t0 + 61 * minute, asleep: true))), ["stretch end unseen", "break start"])
        XCTAssertEqual(said(slept.reports(MacNow(at: t0 + 3 * 60 * minute, idleMs: 0))), ["break end", "stretch start"],
                       "asleep two hours, back at once")
    }

    // MARK: Open conditions keep their labels

    /// An open condition keeps its start's labels, kept across a relaunch:
    /// an app open on something social isn't your work, and its end, even
    /// Your work open an hour is long for the feelings (a pet, a pick-up)
    /// and a noticing; an app open on something social isn't your work.
    func testOnlyYourWorkIsLong() throws {
        func long(_ open: [String: OpenConditions.Open]) -> Double? {
            var s = Feelings.Standing()
            s.open = open
            return Feelings.moment(nil, standing: s, at: t0 + 90 * minute)[.long]
        }
        let social = OpenConditions.Open(since: t0, facts: ["category": "social"])
        XCTAssertNil(long(["app": social]))
        XCTAssertNil(long(["app": .init(since: t0, facts: ["category": "code"])]), "focus says your work")
        XCTAssertEqual(long(["focus": .init(since: t0, facts: ["category": "writing"])]), 1)
        XCTAssertEqual(long(["stretch": .init(since: t0)]), 1)
        // A stretch of an hour or more raises the pet and pick-up asks.
        var s = Feelings.Standing()
        s.open = ["stretch": .init(since: t0)]
        let at = Feelings.moment(nil, standing: s, at: t0 + 61 * minute), before = Feelings.moment(nil, standing: s, at: t0 + 59 * minute)
        let state = Feelings.State()
        for ask in [Actions.pet.id, Actions.pickUp.id] {
            XCTAssertGreaterThan(CharacterPack.active.feelings.askScores(state, at: at)[ask]!, CharacterPack.active.feelings.askScores(state, at: before)[ask]!, ask)
        }
        // The noticing sees what's open with its labels for its facts.
        let checkIn = Event(at: t0 + 90 * minute, source: .clock, type: .checkIn, specificType: "check_in")
        let seen = NoticingRules.seen(at: checkIn, log: Transcript.log().view(now: checkIn.at), open: ["app": social], running: [:],
                                  time: utc)
        XCTAssertEqual(seen.first?.labels.sort, .distraction)
    }

    // MARK: Messages and mail

    /// A badge as `lsappinfo` prints it: its digits, 1 for one with none,
    /// 0 for no badge.
    func testTheBadge() {
        func info(_ label: String) -> String { "\"ApplicationType\"=\"Foreground\"\n\"StatusLabel\"={ \"label\"=\"\(label)\" }\n" }
        XCTAssertEqual(BadgesSource.badge(info("7")), 7)
        XCTAssertEqual(BadgesSource.badge(info("1,125")), 1125, "grouped as this Mac's Mail shows it")
        XCTAssertEqual(BadgesSource.badge(info("99+")), 99)
        XCTAssertEqual(BadgesSource.badge(info("•")), 1, "a badge with no number")
        XCTAssertEqual(BadgesSource.badge(info("١٢")), 12, "digits of another script")
        XCTAssertEqual(BadgesSource.badge(info("")), 0)
        XCTAssertEqual(BadgesSource.badge("\"ApplicationType\"=\"Foreground\"\n\"CFBundleName\"=\"Mail\"\n"), 0, "no badge")
        XCTAssertEqual(BadgesSource.badge(""), 0, "nothing printed")
        // One `lsappinfo` for every app: each block's badge, by its id.
        let two = "\"ApplicationType\"=\"Foreground\"\n\"BundleIdentifierLowerCase\"=\"com.apple.mail\"\n\"StatusLabel\"={ \"label\"=\"3\" }\n"
            + "\"ApplicationType\"=\"Foreground\"\n\"BundleIdentifierLowerCase\"=\"com.apple.mobilesms\"\n\"Version\"=\"1\"\n"
        XCTAssertEqual(BadgesSource.badges(two, of: ["com.apple.mail", "com.apple.MobileSMS", "com.hnc.Discord"]),
                       ["com.apple.mail": 3, "com.apple.MobileSMS": 0], "Discord isn't running")
    }

    /// Lark counts as Messages does, badge and category both.
    func testLarkIsAMessageApp() {
        let lark = "com.larksuite.larkApp"
        XCTAssertTrue(BadgesSource.apps.contains(lark))
        XCTAssertEqual(BadgesSource.badges("\"BundleIdentifierLowerCase\"=\"com.larksuite.larkapp\"\n\"StatusLabel\"={ \"label\"=\"3\" }", of: [lark]), [lark: 3])
        XCTAssertEqual(FrontAppSource.category(bundle: lark), "chat")
    }

    /// A rise is new messages, summed across apps; a fall is you reading;
    /// the badge an app shows at its first two looks, or opens with, or
    /// loads late, is nothing new; nor is a jump of more than 30 at once.
    func testABadgeRising() throws {
        var w = BadgesSource.Watch()
        XCTAssertEqual(said(w.reports(["mail": 1125, "chat": 2])), [], "where it starts from")
        XCTAssertEqual(said(w.reports(["mail": 1125, "chat": 2])), [], "a second look")
        XCTAssertEqual(said(w.reports(["mail": 1127, "chat": 3])), ["mail 3"])
        XCTAssertEqual(said(w.reports(["mail": 1120, "chat": 0])), [], "you read some")
        XCTAssertEqual(said(w.reports(["mail": 1121, "chat": 0, "work": 40])), ["mail 1"], "an app opening with 40 is not 40 new")
        XCTAssertEqual(said(w.reports(["mail": 1121])), [], "the others quit")
        XCTAssertEqual(said(w.reports(["mail": 1121, "work": 0])), [], "one opening again starts over, its badge not loaded yet")
        XCTAssertEqual(said(w.reports(["mail": 1121, "work": 12])), [], "and its badge loading late is nothing new")
        XCTAssertEqual(said(w.reports(["mail": 1121, "work": 13])), ["mail 1"], "from its third look on, a rise is news")
        XCTAssertEqual(said(w.reports(["mail": 1121, "work": 0])), [], "a chat app reconnecting drops its badge")
        XCTAssertEqual(said(w.reports(["mail": 1121, "work": 45])), [], "and the jump back is no news, but where it starts from")
        XCTAssertEqual(said(w.reports(["mail": 1121, "work": 46])), ["mail 1"])
        // Which app never reaches the event: only how many.
        let r = try XCTUnwrap(w.reports(["mail": 1130, "work": 46]).first)
        XCTAssertEqual(r.labels, Signal.Labels(.arrived, .others, .small))
        let json = r.event(at: t0).jsonLine
        XCTAssertTrue(json.contains("\"new\":9"), json)
        for leak in ["Mail", "mail\":", "com.", "work"] { XCTAssertFalse(json.contains(leak), "\(leak) in \(json)") }
    }

    /// Live, only with `BOOP_LIVE_BADGES=1`: this Mac's `lsappinfo` for
    /// all of the source's apps at once, parsed: the running ones, each
    /// with its badge, no badge 0.
    func testLiveBadges() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["BOOP_LIVE_BADGES"] == "1", "live only")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/lsappinfo")
        process.arguments = ["info", "-long"] + BadgesSource.apps.flatMap { ["-app", $0] }
        let out = Pipe()
        process.standardOutput = out
        try process.run()
        let data = out.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        print("live badges: \(BadgesSource.badges(String(decoding: data, as: UTF8.self), of: BadgesSource.apps))")
    }

    // MARK: The calendar

    /// Midnight UTC of a day, for the calendar's clock.
    let midnight: Int64 = 1_790_035_200_000

    func meeting(_ from: Int64, _ to: Int64) -> CalendarSource.Meeting {
        CalendarSource.Meeting(start: midnight + from * minute, end: midnight + to * minute)
    }

    /// Looks every minute from `from` to `to` (minutes after midnight) at `meetings`.
    func calendar(_ w: inout CalendarSource.Watch, _ meetings: [CalendarSource.Meeting], from: Int64, to: Int64) -> [String] {
        stride(from: from, to: to, by: 1).flatMap { m in
            said(w.reports(meetings, at: midnight + m * minute, time: utc)).map { "\(m / 60):\(String(format: "%02d", m % 60)) \($0)" }
        }
    }

    /// The meetings' noticings read the calendars picked for your alerts,
    /// and none while the meeting alerts are off: one switch for both.
    func testTheMeetingSwitchGovernsTheMeetingsNoticings() {
        let picked: Set<String> = ["work", "home"]
        XCTAssertEqual(Agenda.meetingCalendars(picked, enabled: Set(Agenda.Kind.allCases)), picked)
        XCTAssertEqual(Agenda.meetingCalendars(picked, enabled: [.meeting]), picked)
        XCTAssertEqual(Agenda.meetingCalendars(picked, enabled: Set(Agenda.Kind.allCases).subtracting([.meeting])), [])
        XCTAssertEqual(Agenda.meetingCalendars(picked, enabled: []), [], "no calendar kind on")
        XCTAssertEqual(Agenda.meetingCalendars([], enabled: [.meeting]), [])
    }

    /// No meeting soon: that's your meeting alert's. A meeting open while it
    /// runs; one starting right after or inside another ends the first,
    /// so each counts; free from the afternoon, after the last one, once a
    /// day, and ended by the next day.
    func testTheCalendarsDay() {
        var w = CalendarSource.Watch()
        let day = [meeting(10 * 60, 11 * 60), meeting(11 * 60, 11 * 60 + 30), meeting(11 * 60 + 15, 12 * 60 + 30)]
        XCTAssertEqual(calendar(&w, day, from: 9 * 60, to: 13 * 60), [
            "10:00 meeting start", "11:00 meeting end", "11:00 meeting start",
            "11:15 meeting end", "11:15 meeting start", "12:30 meeting end", "12:30 free start",
        ])
        XCTAssertEqual(calendar(&w, day, from: 13 * 60, to: 24 * 60 + 1), ["24:00 free end"], "free till the day ends")
        var w2 = CalendarSource.Watch()
        XCTAssertEqual(calendar(&w2, day, from: 10 * 60 + 30, to: 10 * 60 + 31), ["10:30 meeting start unseen"],
                       "a launch in a meeting: Boop didn't see it begin")
    }

    /// A meeting inside a longer one counts once, and the rest of the
    /// long one after it says nothing: two meetings, not three; a block
    /// around two short ones is three.
    func testNestedMeetings() {
        var w = CalendarSource.Watch()
        XCTAssertEqual(calendar(&w, [meeting(600, 720), meeting(630, 660)], from: 9 * 60, to: 13 * 60), [
            "10:00 meeting start", "10:30 meeting end", "10:30 meeting start",
            "12:00 meeting end", "12:00 free start",
        ])
        var block = CalendarSource.Watch()
        XCTAssertEqual(calendar(&block, [meeting(540, 1020), meeting(600, 630), meeting(840, 900)], from: 8 * 60, to: 18 * 60), [
            "9:00 meeting start", "10:00 meeting end", "10:00 meeting start",
            "14:00 meeting end", "14:00 meeting start", "17:00 meeting end",
        ])
    }

    /// A meeting made longer while it runs goes on: no end and start
    /// again, and its end is the new one.
    func testAMeetingRunsLonger() {
        var w = CalendarSource.Watch()
        XCTAssertEqual(calendar(&w, [meeting(600, 660)], from: 9 * 60 + 57, to: 10 * 60 + 50), ["10:00 meeting start"])
        XCTAssertEqual(calendar(&w, [meeting(600, 690)], from: 10 * 60 + 50, to: 12 * 60), ["11:30 meeting end"])
    }

    /// A start or end found more than 2 minutes late (the Mac asleep)
    /// wasn't seen.
    func testAMeetingFoundLate() {
        var w = CalendarSource.Watch()
        XCTAssertEqual(calendar(&w, [meeting(600, 660)], from: 9 * 60, to: 9 * 60 + 1), [])
        XCTAssertEqual(calendar(&w, [meeting(600, 660)], from: 10 * 60 + 30, to: 10 * 60 + 31), ["10:30 meeting start unseen"])
        XCTAssertEqual(calendar(&w, [meeting(600, 660)], from: 11 * 60 + 10, to: 11 * 60 + 11), ["11:10 meeting end unseen"])
        var onTime = CalendarSource.Watch()
        XCTAssertEqual(calendar(&onTime, [meeting(600, 660)], from: 10 * 60 + 1, to: 10 * 60 + 2), ["10:01 meeting start unseen"],
                       "a first look is always unseen")
        XCTAssertEqual(calendar(&onTime, [meeting(600, 660)], from: 11 * 60 + 2, to: 11 * 60 + 3), ["11:02 meeting end"], "2 minutes is on time")
    }

    /// Free counts only today's meetings.
    func testPastMidnight() {
        var w = CalendarSource.Watch()
        let days = [meeting(600, 660), meeting(24 * 60, 24 * 60 + 5)]
        XCTAssertEqual(calendar(&w, days, from: 11 * 60, to: 12 * 60 + 1), ["12:00 free start"], "tomorrow's meeting isn't left today")
        XCTAssertEqual(calendar(&w, days, from: 23 * 60 + 50, to: 23 * 60 + 56), [], "no soon: the alert's")
    }

    /// Free only in the afternoon of a day with meetings, once none is
    /// left: not in the morning, not with a meeting still to come, not in
    /// the evening, never on a day with none. A meeting put in after ends
    /// it, and it doesn't start again that day. Free at a relaunch's first
    /// look began before Boop looked.
    func testFreeIsAnAfternoon() {
        var empty = CalendarSource.Watch()
        XCTAssertEqual(calendar(&empty, [], from: 8 * 60, to: 16 * 60), [], "a day with no meeting isn't news")
        var morning = CalendarSource.Watch()
        XCTAssertEqual(calendar(&morning, [meeting(540, 600)], from: 8 * 60, to: 12 * 60 + 1),
                       ["9:00 meeting start", "10:00 meeting end", "12:00 free start"], "a morning's meetings: at noon")
        var later = CalendarSource.Watch()
        XCTAssertEqual(calendar(&later, [meeting(16 * 60, 16 * 60 + 30)], from: 12 * 60, to: 16 * 60 + 31),
                       ["16:00 meeting start", "16:30 meeting end", "16:30 free start"])
        var evening = CalendarSource.Watch()
        XCTAssertEqual(calendar(&evening, [meeting(17 * 60, 18 * 60)], from: 16 * 60 + 56, to: 19 * 60),
                       ["17:00 meeting start", "18:00 meeting end"], "after 17:00 it would be the evening")
        var added = CalendarSource.Watch()
        XCTAssertEqual(calendar(&added, [meeting(540, 600)], from: 11 * 60 + 59, to: 12 * 60 + 1), ["12:00 free start"])
        XCTAssertEqual(calendar(&added, [meeting(540, 600), meeting(15 * 60, 16 * 60)], from: 13 * 60, to: 16 * 60 + 1),
                       ["13:00 free end", "15:00 meeting start", "16:00 meeting end"], "once a day")
        var relaunched = CalendarSource.Watch()
        XCTAssertEqual(calendar(&relaunched, [meeting(540, 600)], from: 14 * 60, to: 14 * 60 + 1), ["14:00 free start unseen"])
    }

    /// The calendar's reports carry no fact: never a title or a person.
    func testTheCalendarSaysTimesOnly() throws {
        var w = CalendarSource.Watch()
        let reports = (0..<24 * 60).flatMap { m in w.reports([meeting(600, 660)], at: midnight + Int64(m) * minute, time: utc) }
        XCTAssertEqual(reports.map(\.name).sorted(), ["free", "meeting", "meeting"])
        for r in reports { XCTAssertEqual(r.allowedFacts, [:], r.name) }
        XCTAssertEqual(Signal.Report("meeting", phase: .start, facts: ["title": "1:1 with Ann"])?.event(at: t0).jsonLine.contains("Ann"), false)
    }

    // MARK: The weather

    func weather(_ w: inout WeatherSource.Watch, _ readings: [(code: Int, celsius: Double)]) -> [String] {
        readings.flatMap { said(w.reports(WeatherSource.Reading(code: $0.code, celsius: $0.celsius))) }
    }

    /// WMO codes: drizzle, rain, showers and storms are rain; snow is snow.
    func testTheWeatherCodes() {
        for code in [51, 55, 56, 61, 65, 67, 80, 82, 95, 99] { XCTAssertEqual(WeatherSource.kind(code), "rain", "\(code)") }
        for code in [71, 75, 77, 85, 86] { XCTAssertEqual(WeatherSource.kind(code), "snow", "\(code)") }
        for code in [0, 1, 2, 3, 45, 48] { XCTAssertNil(WeatherSource.kind(code), "\(code)") }
    }

    /// Rain and snow start with the code and stop after two readings
    /// without it; rain turning to snow ends it unseen (replaced); hot from 30
    /// degrees and cold from 0, each ending only 2 degrees back, with the
    /// degrees on the start.
    func testTheWeatherWatch() {
        var w = WeatherSource.Watch()
        XCTAssertEqual(weather(&w, [(1, 20), (61, 19), (80, 19), (3, 21)]), ["rain start"], "one dry reading isn't the end")
        XCTAssertEqual(weather(&w, [(3, 21)]), ["rain end"], "two are")
        XCTAssertEqual(weather(&w, [(61, 20), (3, 20), (61, 20), (3, 20)]), ["rain start"], "a dry quarter hour in a shower")
        XCTAssertEqual(weather(&w, [(71, -1)]), ["rain end unseen", "snow start", "cold start -1"], "rain turning to snow")
        XCTAssertEqual(weather(&w, [(73, 0.4), (3, 1.9), (3, 1.9)]), ["snow end"], "the cold holds near the edge")
        XCTAssertEqual(weather(&w, [(3, 2.1)]), ["cold end"])
        XCTAssertEqual(weather(&w, [(0, 29.6), (0, 30.2), (0, 29.1), (0, 28.4)]), ["hot start 30"], "no flapping at the edge")
        XCTAssertEqual(weather(&w, [(95, 27.9)]), ["rain start", "hot end"])
        XCTAssertEqual(said(w.clearAll()), ["rain end unseen"], "no city, or no reading: what's open ends, unseen")
        XCTAssertEqual(said(w.clearAll()), [])
        XCTAssertEqual(weather(&w, [(61, 10), (3, 10), (3, 10), (61, 10)]), ["rain start unseen", "rain end", "rain start"],
                       "after a time with no reading, what's true at the first began before Boop looked")
        // Only the degrees reach an event; and heat that was there at the
        // first reading is unseen.
        var hot = WeatherSource.Watch()
        let start = hot.reports(WeatherSource.Reading(code: 0, celsius: 34.4))
        XCTAssertEqual(start.first?.event(at: t0).data["degrees"]?.int, 34)
        XCTAssertEqual(start.first?.event(at: t0).data["unseen"]?.string, "first look")
        XCTAssertEqual(start.first?.labels, Signal.Labels(.started, .you, .medium))
        XCTAssertEqual(weather(&hot, [(61, 30), (95, 30)]), ["rain start"], "a storm is rain too")
        XCTAssertEqual(said(hot.reports(WeatherSource.Reading(code: 71, celsius: 30))), ["rain end unseen", "snow start"],
                       "and snow after it replaces it")
        XCTAssertEqual(said(hot.reports(WeatherSource.Reading(code: 61, celsius: 30))), ["snow end unseen", "rain start"], "and back")
    }

    /// In Fahrenheit where the Mac's region says so; hot and cold still
    /// start at the same heat.
    func testTheDegreesInFahrenheit() {
        var us = WeatherSource.Watch(fahrenheit: true)
        XCTAssertEqual(said(us.reports(WeatherSource.Reading(code: 0, celsius: 29))), [], "84 °F isn't hot yet")
        XCTAssertEqual(said(us.reports(WeatherSource.Reading(code: 0, celsius: 34.4))), ["hot start 94"])
        XCTAssertEqual(said(us.reports(WeatherSource.Reading(code: 0, celsius: -4))), ["hot end", "cold start 25"])
    }

    /// The questions: the city alone to find it, its coordinates alone for
    /// the weather; and the answers read.
    func testOpenMeteosQuestionsAndAnswers() throws {
        let find = try XCTUnwrap(WeatherSource.findURL("São Paulo & co"))
        XCTAssertEqual(find.host, "geocoding-api.open-meteo.com")
        let items = try XCTUnwrap(URLComponents(url: find, resolvingAgainstBaseURL: false)?.queryItems)
        XCTAssertEqual(items, [URLQueryItem(name: "name", value: "São Paulo & co"), URLQueryItem(name: "count", value: "1")])
        XCTAssertFalse(find.absoluteString.contains(" "), "encoded")
        let place = WeatherSource.Place(city: "Singapore", latitude: 1.28967, longitude: 103.85007)
        XCTAssertEqual(WeatherSource.nowURL(place)?.absoluteString,
                       "https://api.open-meteo.com/v1/forecast?latitude=1.2897&longitude=103.8501&current=temperature_2m,weather_code")
        let found = Data(#"{"results":[{"id":2988507,"name":"Paris","latitude":48.85341,"longitude":2.3488,"country":"France"}]}"#.utf8)
        let paris = WeatherSource.Place(city: "paris", latitude: 48.85341, longitude: 2.3488, name: "Paris", country: "France")
        XCTAssertEqual(WeatherSource.lookup(found, city: "paris"), .found(paris))
        XCTAssertEqual(paris.found, "Paris, France", "what Settings shows")
        XCTAssertEqual(place.found, "Singapore", "no country found")
        XCTAssertEqual(WeatherSource.Place(city: "sg", latitude: 0, longitude: 0, name: "Singapore", country: "Singapore").found, "Singapore")
        XCTAssertEqual(WeatherSource.lookup(Data(#"{"generationtime_ms":0.5}"#.utf8), city: "Nowhere"), .notFound)
        XCTAssertNil(WeatherSource.lookup(Data("<html>".utf8), city: "Nowhere"), "an answer it can't read: asked again later")
        let now = Data(#"{"latitude":1.28,"current_units":{},"current":{"time":"2026-12-14T10:00","interval":900,"temperature_2m":31.2,"weather_code":80}}"#.utf8)
        XCTAssertEqual(WeatherSource.reading(now), WeatherSource.Reading(code: 80, celsius: 31.2))
        XCTAssertNil(WeatherSource.reading(Data("oops".utf8)))
    }

    /// The reader asks nothing with no city; with one, it finds it once,
    /// says what it found, and asks for the weather at the place it's
    /// handed every 15 minutes, never sooner. An answer for a city you've
    /// since changed is dropped; with no reading for an hour, or another
    /// city, what's open ends unseen; after stop, nothing.
    func testTheWeatherReader() throws {
        let clock = VirtualClock(t0)
        let net = Network()
        let reader = WeatherReader(log: { _ in }, fahrenheit: false, clock: { clock.now }) { url, done in
            let body = url.host == "geocoding-api.open-meteo.com"
                ? url.query?.contains("Nowhere") == true ? #"{"generationtime_ms":0.4}"#
                : #"{"results":[{"latitude":1.29,"longitude":103.85,"name":"Singapore","country":"Singapore"}]}"#
                : #"{"current":{"temperature_2m":31.0,"weather_code":61}}"#
            net.ask(url) { done($0 ? Data(body.utf8) : nil) }
        }
        let got = Network()
        func said() -> [String] { self.said(got.reports) }
        func wait(_ done: () -> Bool) {
            let deadline = Date().addingTimeInterval(5)
            while !done(), Date() < deadline { Thread.sleep(forTimeInterval: 0.01) }
        }
        func look(after ms: Int64) {
            clock.now += ms
            reader.lookNow()
        }
        let lookups = Lookups()
        func city(_ city: String?, _ place: WeatherSource.Place? = nil) {
            reader.setCity(city, place: place) { lookups.add($0, $1) }
            reader.lookNow()
        }
        reader.start { got.add($0) }
        defer { reader.stop() }
        reader.lookNow()
        XCTAssertEqual(net.hosts, [], "no city: nothing asked")
        city("Singapore")
        wait { lookups.all.count == 1 }
        XCTAssertEqual(net.hosts, ["geocoding-api.open-meteo.com"])
        guard case .found(let place)? = lookups.all.first?.1 else {
            XCTFail("not found")
            return
        }
        XCTAssertEqual(place.found, "Singapore")
        look(after: minute)
        XCTAssertEqual(net.hosts.count, 1, "not again before the place comes back")
        city("Singapore", place)
        wait { got.reports.count == 2 }
        XCTAssertEqual(net.hosts.last, "api.open-meteo.com")
        XCTAssertEqual(said(), ["rain start unseen", "hot start 31 unseen"])
        look(after: 10 * minute)
        XCTAssertEqual(net.hosts.count, 2, "not due yet")

        // You change the city while it asks: the answer is dropped, and
        // what was open ends.
        net.hold = true
        look(after: 10 * minute)
        XCTAssertEqual(net.hosts.count, 3)
        city("Nowhere")
        net.hold = false
        net.release()
        look(after: 0)
        wait { lookups.all.count == 2 }
        XCTAssertEqual(said(), ["rain start unseen", "hot start 31 unseen", "hot end unseen", "rain end unseen"])
        XCTAssertEqual(net.hosts.count, 4, "it asked for Nowhere")
        XCTAssertEqual(lookups.all.last?.0, "Nowhere")
        XCTAssertEqual(lookups.all.last?.1, .notFound)
        look(after: 5 * minute)
        XCTAssertEqual(net.hosts.count, 4, "not again within the turn")

        // No reading for an hour: what's open ends.
        city("Singapore", place)
        wait { got.reports.count == 6 }
        net.fail = true
        for _ in 0..<4 { look(after: 15 * minute) }
        wait { got.reports.count == 8 }
        XCTAssertEqual(said().suffix(4), ["rain start unseen", "hot start 31 unseen", "hot end unseen", "rain end unseen"])

        // After stop, an answer still on its way says nothing.
        net.fail = false
        net.hold = true
        look(after: 15 * minute)
        reader.stop()
        net.release()
        reader.lookNow()
        XCTAssertEqual(got.reports.count, 8)
    }

    /// What finding cities came to, from any thread.
    final class Lookups: @unchecked Sendable {
        private let lock = NSLock()
        private var got: [(String, WeatherSource.Lookup)] = []
        var all: [(String, WeatherSource.Lookup)] { lock.withLock { got } }
        func add(_ city: String, _ lookup: WeatherSource.Lookup) { lock.withLock { got.append((city, lookup)) } }
    }

    /// A fake network's questions, and what a reader reported, from any
    /// thread.
    final class Network: @unchecked Sendable {
        private let lock = NSLock()
        private var urls: [URL] = []
        private var held: [() -> Void] = []
        private var got: [Signal.Report] = []
        /// Hold the answers until `release`; fail every question.
        var hold = false
        var fail = false

        var hosts: [String] { lock.withLock { urls.map { $0.host ?? "" } } }
        var reports: [Signal.Report] { lock.withLock { got } }

        func ask(_ url: URL, answer: @escaping (Bool) -> Void) {
            let ok = !fail
            lock.withLock { urls.append(url) }
            if hold { lock.withLock { held.append { answer(ok) } } } else { answer(ok) }
        }

        func release() {
            for answer in lock.withLock({ defer { held = [] }; return held }) { answer() }
        }

        func add(_ r: Signal.Report) { lock.withLock { got.append(r) } }
    }

    /// What a live question answered.
    final class Asked: @unchecked Sendable {
        var data: Data?
    }

    /// Live, only with `BOOP_LIVE_WEATHER=1`: Open-Meteo, asked for
    /// Singapore, over the network as the app asks it.
    func testLiveWeather() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["BOOP_LIVE_WEATHER"] == "1", "live only")
        func ask(_ url: URL) -> Data? {
            let done = DispatchSemaphore(value: 0)
            let got = Asked()
            WeatherReader.network(url) { data in
                got.data = data
                done.signal()
            }
            _ = done.wait(timeout: .now() + WeatherReader.timeout + 5)
            return got.data
        }
        guard case .found(let place) = try XCTUnwrap(ask(XCTUnwrap(WeatherSource.findURL("Singapore"))).flatMap({ WeatherSource.lookup($0, city: "Singapore") }))
        else {
            XCTFail("Singapore not found")
            return
        }
        let reading = try XCTUnwrap(ask(XCTUnwrap(WeatherSource.nowURL(place))).flatMap(WeatherSource.reading))
        print("live weather: \(place.found) at \(place.latitude), \(place.longitude): code \(reading.code), \(reading.celsius) °C, kind \(WeatherSource.kind(reading.code) ?? "none")")
    }
}

extension FrontAppSource.Watch {
    /// A look at `look`'s category and `MacNow`, for short asserts.
    mutating func reports(_ look: (String, MacNow)) -> [Signal.Report] { reports(look.0, look.1) }
}
