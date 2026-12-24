import AgentHooks
import BoopKit
import SwiftUI

// Acts 6 to 8: the agents, a few small things, and the finale.

/// Act 6: which agents to watch, then a live hello from one of them, which
/// proves the hooks reach Boop.
struct AgentsAct: View {
    @ObservedObject var model: OnboardingModel
    @ObservedObject var app: AppModel
    /// The hello is taking a while.
    @ViewState private var slow = false
    /// The nightly question's switch, before a runtime says it back.
    @ViewState private var dreams: Bool?

    init(model: OnboardingModel) {
        self.model = model
        app = model.app
    }

    var body: some View {
        // Once connected, the hello card holds the face: one slime on the
        // page at a time.
        ActFrame(kind: .list, title: model.connected ? "Say hi from your agent" : model.detectedAgents.isEmpty ? "No agents to watch yet" : "Which agents should I watch?",
                 lead: model.connected || model.detectedAgents.isEmpty ? nil
                     : "I add my hooks to their settings file, so they tell me what they're up to. You can take them out any time, in my Settings. I never approve, deny or block anything.",
                 faced: !model.connected, bar: bar) {
            OnboardingBuddy(model: model, snapshot: model.look, size: ActSize.side, face: .idle)
        } content: {
            if model.connected {
                hello
            } else if model.detectedAgents.isEmpty {
                Card(padding: Theme.gutter) {
                    VStack(alignment: .leading, spacing: Theme.gapSnug) {
                        Text("I watch Claude Code and Codex, the AI tools that write code for you. I can't find either on this Mac. "
                            + "If you get one, connect it in my Settings, and I'll keep an eye on it.")
                        Text("Until then I'm still good company. Poke me, stroke me, or talk to me.")
                    }
                    .font(.note).foregroundStyle(Theme.inkSoft)
                    .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                choose
            }
        }
    }

    // MARK: Choosing

    private var choose: some View {
        VStack(alignment: .leading, spacing: Theme.gap) {
            // One height for both: the taller one's.
            HStack(spacing: Theme.gap) {
                ForEach(Agent.allCases, id: \.self) { agent in agentCard(agent) }
            }
            .fixedSize(horizontal: false, vertical: true)
            Group {
                if !app.ownsHooks {
                    Text("This copy of Boop leaves the hooks to your everyday Boop. Connect only listens for the hello.")
                        .foregroundStyle(Theme.inkSoft)
                } else if !app.installer.clientInPlace {
                    Text(AppModel.clientMissing + " Then connect your agents in Settings.")
                        .foregroundStyle(Theme.clayInk)
                }
                ForEach(Agent.allCases.filter { app.hookErrors[$0] != nil }, id: \.self) { agent in
                    Text("Couldn't connect \(agent.displayName): \(app.hookErrors[agent] ?? "")")
                        .foregroundStyle(Theme.clayInk)
                }
            }
            .font(.body)
            .fixedSize(horizontal: false, vertical: true)
            if app.ownsHooks, !model.detectedAgents.isEmpty { night }
            Button {
                withAnimation(.boopSettle) { model.showHooks.toggle() }
            } label: {
                HStack(spacing: Theme.gapTight) {
                    Image(systemName: model.showHooks ? "chevron.down" : "chevron.right").foregroundStyle(Theme.ink)
                    Text("See exactly what gets added")
                }
                .font(.note)
            }
            .buttonStyle(.quiet)
            .padding(.leading, -Theme.gapSnug)
            if model.showHooks { hooks }
        }
    }

    /// The one thing Boop asks of your plan before you pick Lively: said,
    /// with its switch, where you say yes, not only in the panel.
    private var night: some View {
        let on = dreams ?? app.dreams
        let agents = model.detectedAgents.map(\.displayName).joined(separator: " or ")
        return Card(padding: Theme.gutter) {
            HStack(spacing: Theme.gap) {
                VStack(alignment: .leading, spacing: Theme.hair) {
                    Text("Let me learn at night").font(.boopHeading)
                    Text(on ? "Once a night, on your plan, I ask your \(agents) what to remember: what got done, how you sounded, and what you told me. Never your code."
                         : "Off. I ask \(agents) nothing at night, and learn nothing new. Settings has this switch too.")
                        .font(.body).foregroundStyle(Theme.inkSoft)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Toggle("Let me learn at night", isOn: Binding(get: { on }, set: { value in
                    dreams = value
                    app.change { $0.dreams = value }
                }))
                .toggleStyle(.boop).labelsHidden()
            }
        }
    }

    /// What the hooks are in words, then the hooks themselves, agent by
    /// agent: a panel that scrolls, with a fade at its foot, and its
    /// scroller showing for a moment as it opens.
    private var hooks: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.gap) {
                ForEach(Self.whatHooksDo, id: \.title) { part in
                    VStack(alignment: .leading, spacing: Theme.hair) {
                        Text(part.title).font(.bodyStrong)
                        Text(part.words).font(.body).foregroundStyle(Theme.inkSoft)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: ActSize.heroBody, alignment: .leading)
                    }
                }
                ForEach(model.detectedAgents, id: \.self) { agent in additions(agent) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Theme.gap)
            .textSelection(.enabled)
        }
        .scrollIndicatorsFlash(onAppear: true)
        .mask {
            VStack(spacing: 0) {
                Color.black
                LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: ActSize.fade)
            }
        }
        .frame(height: ActSize.panel)
        .background(Theme.well, in: RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
    }

    /// What the hooks are and what they promise, in words, before the
    /// entries themselves: the short of it first, so nobody has to scroll
    /// to the way out.
    static let whatHooksDo: [(title: String, words: String)] = [
        ("What I add",
         "Hooks: small notes your agent sends me as it works. One when a session starts or ends, when you send a prompt, when it "
            + "uses a tool, when it asks for your OK, and when it finishes. When I'm not running, your agent carries on as usual."),
        ("Where the notes go",
         "To me, here on this Mac. Other people's Boops never see them."),
        ("When I use your plan",
         "Once a night, while I sleep, I ask your own Claude Code or Codex one question: what is worth remembering of your day. "
            + "It gets what your agents got done, by project, and what you said to me. Of your prompts to them, only what kind of thing you asked for, and a word like \"still broken\" that says how it's going. No code. Settings has a switch for it. "
            + "Nothing else, unless you pick a personality for me: I ask you that later."),
        ("How to take it out",
         "Settings, then Agents, then Disconnect. Uninstall does it too. I keep a copy of each file before I change it, and your own hooks stay as they are."),
        ("What a note says",
         "Your prompt, your agent's last reply, and a glimpse of each step: a command's name, a file's name, a word it searched for. "
            + "Anything shaped like a key is left out. The note itself goes nowhere else, unless you pick a personality for me later: then short bits of it go to your own Claude Code or Codex. The newest glimpse shows on my screen, where anyone at your desk can read it."),
        ("What I tell your agent",
         "Who I am and what I remember, as a session starts, so it can hand me a line or leave me a note."),
    ]

    /// One agent's entries: the file, its hooks, the ones that run only
    /// for some types, the command every one runs, and anything else that
    /// changes.
    private func additions(_ agent: Agent) -> some View {
        let added = Additions(app.installer, agent)
        return VStack(alignment: .leading, spacing: Theme.gapTight) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.gapSnug) {
                Text(agent.displayName).font(.boopLabel)
                Text(added.file).font(.mono).foregroundStyle(Theme.inkSoft)
            }
            Text("\(added.hooks.count) hooks: " + added.hooks.joined(separator: " · "))
                .font(.mono)
                .fixedSize(horizontal: false, vertical: true)
            ForEach(added.only, id: \.hook) { only in
                Text("\(only.hook) runs only for \(only.types.joined(separator: ", ")).")
                    .caption()
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: Theme.hair) {
                Text("Each one runs").caption()
                Text(added.command).font(.mono)
                    .fixedSize(horizontal: false, vertical: true)
                Text("--keep-text sends me your prompt, the reply and the glimpses. --context tells your agent who I am.").caption()
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(added.also, id: \.self) { also in
                Text(also).caption()
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(Theme.gap)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.paper, in: RoundedRectangle(cornerRadius: Theme.wellRadius, style: .continuous))
    }

    /// An agent: found, with its switch; not found, said plainly, with no
    /// switch to fade.
    private func agentCard(_ agent: Agent) -> some View {
        let found = app.installer.detected(agent)
        let on = found && app.installer.clientInPlace && app.setup.agents.contains(agent)
        return Card(padding: Theme.gutter, fills: true) {
            HStack(spacing: Theme.gap) {
                VStack(alignment: .leading, spacing: Theme.hair) {
                    Text(agent.displayName).font(.boopHeading)
                    Text(found ? "Found on this Mac" : "Not found on this Mac")
                        .font(found ? .bodyStrong : .body)
                        .foregroundStyle(found ? Theme.sageInk : Theme.inkSoft)
                    if found {
                        Text(Additions(app.installer, agent).file).font(.mono).foregroundStyle(Theme.inkSoft)
                            .lineLimit(1).truncationMode(.middle) // cut: a long path, whole in the panel below
                    }
                    // Said before it's relied on: Settings says it too.
                    if found, agent == .codex {
                        Text("I see its work, questions and finishes, but not yet when it asks for your OK.")
                            .font(.body).foregroundStyle(Theme.inkSoft)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 0)
                Group {
                    if found {
                        Toggle("Watch \(agent.displayName)", isOn: Binding(get: { on }, set: { value in
                            if value { app.setup.agents.insert(agent) } else { app.setup.agents.remove(agent) }
                        }))
                        .toggleStyle(.boop).labelsHidden()
                        .disabled(!app.installer.clientInPlace)
                    } else {
                        Chip("Not installed")
                    }
                }
                .frame(height: ActSize.control)
            }
        }
    }

    // MARK: The live hello

    /// How long a hello may take before the act says what could be wrong.
    private static let slowAfter: Duration = .seconds(45)

    private var hello: some View {
        let names = Agent.allCases.filter { app.setup.agents.contains($0) && app.installer.detected($0) }.map(\.displayName)
        let which = names.first ?? "Claude Code"
        let heard = model.heard.map { Agent(rawValue: $0)?.displayName ?? which }
        let touring = heard != nil && model.tours
        return VStack(spacing: touring ? Theme.gapSnug : Theme.gap) {
            HStack(spacing: Theme.gapSection) {
                // After the hello, the board's own state, so your agent's
                // work shows on it here too.
                OnboardingBuddy(model: model, snapshot: heard == nil ? .onboarding(mood: "curious") : model.live,
                                size: touring ? Self.touringFace : Self.helloFace)
                    // On the dark card the glass needs its edge in either appearance.
                    .overlay(RoundedRectangle(cornerRadius: (touring ? Self.touringFace : Self.helloFace) * 0.27)
                        .strokeBorder(Theme.terminalEdge, lineWidth: 1))
                VStack(alignment: .leading, spacing: Theme.gapTight) {
                    Text(heard == nil ? "Open a new \(which) session, and ask it to list the files here" : "Heard you!")
                        .font(.boopTitle).foregroundStyle(Color(hex: Palette.inkDark))
                        .fixedSize(horizontal: false, vertical: true)
                    Text(heard.map { "\($0) is connected." + (touring ? " Now let me show you around." : " I'll be watching.") }
                        ?? "I'll wave the moment I hear from it.")
                        .font(.note).foregroundStyle(Color(hex: Palette.inkSoftDark))
                    if heard != nil {
                        Label("Connected", systemImage: "checkmark.circle.fill")
                            .font(.bodyStrong).foregroundStyle(Color(hex: Palette.sageInkDark))
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(touring ? Theme.gap : Theme.gapSection)
            .terminalCard()
            .animation(.boopPop, value: model.heard)
            ForEach(Agent.allCases.filter { app.hookErrors[$0] != nil }, id: \.self) { agent in
                Text("Couldn't connect \(agent.displayName): \(app.hookErrors[agent] ?? "")")
                    .font(.body).foregroundStyle(Theme.clayInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if touring {
                tourSteps
            } else if heard != nil {
                Text("My little monitor shows what your agent is doing, and the line at the top of my screen says it in words. Once we're done, click any agent in my menu up top to jump to it.")
                    .font(.body).foregroundStyle(Theme.inkSoft).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text(slow ? "Nothing yet. It has to be a session you opened after you pressed Connect."
                    : "Sessions that are already open don't know me yet. Restart one when it suits you, and I'll see it too.")
                    .font(.body).foregroundStyle(Theme.inkSoft)
                    .task {
                        try? await Task.sleep(for: Self.slowAfter)
                        if !Task.isCancelled { slow = true }
                    }
                // Codex may hold a new hook till you've looked at it, and says so only there.
                if app.setup.agents.contains(.codex), app.installer.detected(.codex) {
                    Text("Codex may want your OK on new hooks first. If I stay quiet, type /hooks in it and allow mine.")
                        .font(.body).foregroundStyle(Theme.inkSoft)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        // The tour's first step: your agent's work showing on Boop.
        .onChange(of: model.wordsShowing, initial: true) { _, showing in
            if showing, model.tours { model.sawWords() }
        }
        // Its second: Boop cheers for the finished turn until it's tapped.
        .task(id: model.tours && model.tourDue == .cheer) {
            if model.tours, model.tourDue == .cheer { await model.cheer() }
        }
    }

    // MARK: The tour

    /// What the tour asks of you on the board, a step at a time: each is
    /// done there, and the window ticks it.
    private var tourSteps: some View {
        let due = model.tourDue, tap = model.onSimulator ? "click" : "tap"
        func step(_ step: Onboarding.Progress.Tour, _ title: String, _ detail: String) -> some View {
            StepRow(number: step.rawValue + 1, title: title, detail: detail, done: model.tour.contains(step),
                    waiting: due == step, compact: true)
        }
        return VStack(spacing: Theme.gapTight) {
            step(.words, "Watch my screen", model.tour.contains(.words)
                 ? "My monitor shows what your agent is doing, and the line at the top says it in words."
                 : "What your agent is doing shows on my monitor, and in the line at the top. Nothing yet? Ask it to list the files here.")
            step(.cheer, "When I cheer, \(tap) me", due == .cheer && model.finishedThread == nil
                 ? "When your agent finishes, I cheer and hold up its name. \(tap.capitalized) me, and I take you to it."
                 : "Your agent finished. For practice, I cheer till you \(tap) me. Then I take you to it.")
            step(.drawer, model.onSimulator ? "Drag up from the bottom of my screen" : "Swipe up from my bottom edge",
                 (model.onSimulator ? "Start inside my screen: holding my case moves me. " : "") + "Every agent you have open is in there.")
            step(.row, "\(tap.capitalized) your agent, then its name", "It comes to the front. \(tap.capitalized) its name at the top, and it opens right where it runs.")
        }
    }

    /// The hello card's face, and the smaller one while it tours.
    static let helloFace: CGFloat = 104, touringFace: CGFloat = SlimeFace.zoomBelow

    private var bar: ActBar {
        if model.connected {
            // Until an agent says hi, moving on is "later"; after, on a board
            // that tours, the tour comes first.
            // The tour waits on the board and the agent (a turn to finish,
            // the drawer), so it can always be skipped.
            let mayLeave = model.progress.mayLeaveAgents(tours: model.tours)
            let skip: (label: String, action: () -> Void)? = mayLeave ? nil : (label: "Skip the tour", action: { model.next() })
            return ActBar(model: model, next: model.heard == nil ? "I'll try it later" : "Next", enabled: mayLeave, quiet: skip)
        } else if model.detectedAgents.isEmpty || !app.installer.clientInPlace {
            return ActBar(model: model)
        } else {
            return ActBar(model: model, next: "Connect", enabled: !app.setup.agents.isEmpty) { model.connectAgents() }
        }
    }
}

/// What installing adds for an agent, as the installer's preview says it:
/// a line per hook, `Hook (types) → command`, then, after a blank line,
/// what else changes (Codex's switch). Paths start at `~`.
struct Additions {
    var file: String
    var hooks: [String] = []
    /// The hooks that run only for some types, and which.
    var only: [(hook: String, types: [String])] = []
    var command: String
    var also: [String] = []

    init(_ installer: HookInstaller, _ agent: Agent) {
        func home(_ text: String) -> String { text.replacingOccurrences(of: installer.home.path, with: "~") }
        file = home(installer.configURL(agent).path)
        command = home(installer.command(agent))
        var paragraphs = installer.preview(agent).components(separatedBy: "\n\n")
        let lines = paragraphs.isEmpty ? [] : paragraphs.removeFirst().components(separatedBy: "\n")
        let runs = " → " + installer.command(agent)
        for line in lines {
            let hook = line.hasSuffix(runs) ? String(line.dropLast(runs.count)) : line
            if let open = hook.range(of: " ("), hook.hasSuffix(")") {
                let name = String(hook[..<open.lowerBound])
                hooks.append(name)
                only.append((name, hook[open.upperBound...].dropLast().components(separatedBy: "|")))
            } else {
                hooks.append(hook)
            }
        }
        also = paragraphs.map(home)
    }
}

/// Act 7: opening at login, and the microphone, unless act 5's push-to-talk
/// had it allowed, each one card and each skippable.
struct SmallThingsAct: View {
    @ObservedObject var model: OnboardingModel
    @ObservedObject var app: AppModel
    /// The volume picked here, before a runtime says it back.
    @ViewState private var volume: Int?

    init(model: OnboardingModel) {
        self.model = model
        app = model.app
    }

    var body: some View {
        ActFrame(kind: .list, title: "A few small things", bar: ActBar(model: model)) {
            OnboardingBuddy(model: model, snapshot: model.look, size: ActSize.side, face: .idle)
        } content: {
            VStack(spacing: Theme.gapSnug) {
                login
                loudness
                if model.askMic { mic }
            }
        }
    }

    private var loudness: some View {
        let vol = volume ?? app.volume
        return SmallThing("How loud should I be?", icon: vol == 0 ? "speaker.slash" : "speaker.wave.2",
                          detail: vol == 0 ? "Silent. I still show everything on my screen. Turn me up any time in Settings."
                              : "I knock, cheer and talk out loud. All the way down, I'm silent. Hush, in my menu, quiets me for a while.") {
            StepSlider(value: Binding(get: { vol }, set: { vol in
                volume = vol
                app.change { $0.volume = vol }
                OnboardingSound.enabled = vol > 0
            }), most: 10)
            .accessibilityLabel("Volume")
        }
    }

    private var login: some View {
        SmallThing("I'll be here when you log in", icon: "power", detail: loginDetail) {
            if app.loginItemState == .needsApproval {
                Button("Open") { NSWorkspace.shared.open(LoginItem.settingsURL) }.buttonStyle(ActControlStyle())
            } else if app.loginItemState == .unavailable {
                // It can't be switched here: the detail says why, and no
                // dead switch stands beside it.
                Color.clear
            } else {
                Toggle("Open at login", isOn: Binding(get: { app.loginItemState == .on }, set: {
                    model.loginTouched = true
                    app.setOpenAtLogin($0)
                }))
                .toggleStyle(.boop).labelsHidden()
            }
        }
        // Back from System Settings, where Open sent you to allow it.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            app.refreshLoginItem()
        }
    }

    private var loginDetail: String {
        if let why = app.loginItemError { return "Couldn't change it: \(why)" }
        return switch app.loginItemState {
        case .on, .off: "I can only watch your agents while I'm open. Change it any time in Settings."
        case .needsApproval: "Allow me in System Settings, under General, Login Items."
        case .unavailable: "Only Boop.app can open at login, and this copy runs from a terminal."
        }
    }

    private var mic: some View {
        SmallThing("Want to talk to me?", icon: "mic", detail: micDetail) {
            switch model.mic {
            case .notAsked: Button("Allow") { model.askForMic() }.buttonStyle(ActControlStyle())
            case .asking: ProgressView().controlSize(.small)
            case .allowed: Image(systemName: "checkmark.circle.fill").font(.boopTitle).foregroundStyle(Theme.sageSignal)
            case .refused(let why):
                if let url = SpeechListener.settings(for: why) {
                    Button("Open") { NSWorkspace.shared.open(url) }.buttonStyle(.row)
                        .accessibilityLabel("Open Privacy & Security")
                }
            }
        }
    }

    private var micDetail: String {
        switch model.mic {
        case .refused(let why): why
        case .allowed: "All set. Hold my button or press Talk, then speak."
        default: "Hold my button, or press Talk in my menu. macOS will ask for the microphone and speech. Your voice stays on this Mac"
            + (app.status?.writerTools.isEmpty == false ? ". The words go only to your own Claude Code or Codex, if I think with it." : ", and so do the words.")
        }
    }
}

/// Act 8: a celebration, on screen and on the board, the four ways to
/// reach Boop worth remembering, and off to the menu bar. Without a board,
/// the Mac's way of each, and that the board is found once it's plugged in.
struct FinaleAct: View {
    @ObservedObject var model: OnboardingModel

    var body: some View {
        ActFrame(kind: .hero, title: "\(model.name) is all set!",
                 bar: ActBar(model: model, next: "Let's go!") { model.finish() }) {
            OnboardingBuddy(model: model, snapshot: model.look, size: ActSize.hero)
                .rotationEffect(.degrees(-4))
        } content: {
            VStack(spacing: Theme.gapSnug) {
                ForEach(Array(stride(from: 0, to: tips.count, by: 2)), id: \.self) { row in
                    HStack(alignment: .top, spacing: Theme.gapSnug) {
                        ForEach(tips[row..<min(row + 2, tips.count)], id: \.title) { tip($0) }
                    }
                    // Both tips of a row as tall as the taller.
                    .fixedSize(horizontal: false, vertical: true)
                }
                Text(after).font(.note).foregroundStyle(Theme.inkSoft)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, Theme.gapTight)
            }
        }
        .task { model.feed.reaction(Moment(anim: "task_complete", outcome: .success)) }
    }

    private struct Tip {
        var icon: String, title: String, detail: String, amber = false
    }

    /// Where the rest is, for later: a gadget that comes after a start on
    /// the screen, and the way to turn Boop down, or off.
    private var after: String {
        (model.onSimulator ? "Got the gadget later? Switch off “\(model.name) on this Mac” in Settings, under More, and I'll move in. " : "")
            + "Want me quieter, renamed or gone? It's all in Settings."
    }

    /// The four ways to reach Boop worth remembering: the board's, or the
    /// Mac's without one.
    private var tips: [Tip] {
        var tips: [Tip]
        if model.hasBoard {
            tips = [Tip(icon: "mic", title: "Hold my button", detail: "or click Talk in my menu, and ask how your agents are doing"),
                    Tip(icon: "bell", title: "Amber, or cheering?", detail: "\(model.onSimulator ? "Click" : "Tap") me, and I take you to that agent", amber: true)]
            // Everyone finds the poke; nobody finds the drawer.
            tips.append(model.tours
                ? Tip(icon: "rectangle.bottomhalf.inset.filled", title: model.onSimulator ? "Drag up from the bottom" : "Swipe up from the bottom",
                      detail: "for every agent you have open")
                : Tip(icon: "hand.tap", title: model.onSimulator ? "Click my screen" : "Tap my screen", detail: "to poke me"))
        } else {
            tips = [Tip(icon: "powerplug", title: "Got my body?", detail: "plug it in, and I'll find it"),
                    Tip(icon: "mic", title: "Click Talk", detail: "in my menu, and ask how your agents are doing"),
                    Tip(icon: "bell", title: "Amber? Click me", detail: "up top, to see who's waiting", amber: true)]
        }
        return tips + [Tip(icon: "menubar.arrow.up.rectangle", title: "Find me up top", detail: "in the menu bar: Talk, Settings and Quit are there")]
    }

    /// A tip; amber's, which is what it means, has its dot.
    private func tip(_ tip: Tip) -> some View {
        Card {
            HStack(alignment: .top, spacing: Theme.gapSnug) {
                Image(systemName: tip.icon).font(.lead.weight(.medium)).foregroundStyle(Theme.ink)
                    .frame(width: Theme.target, height: Theme.target)
                VStack(alignment: .leading, spacing: Theme.hair) {
                    HStack(spacing: Theme.gapSnug) {
                        Text(tip.title).font(.boopHeading)
                        if tip.amber { StateDot(tone: Theme.amber) }
                    }
                    Text(tip.detail).font(.body).foregroundStyle(Theme.inkSoft)
                }
            }
            .frame(maxHeight: .infinity, alignment: .top)
        }
    }
}

/// One of act 7's small things: its title and why, and its control in the
/// column every card shares, so they line up down the act.
struct SmallThing<Control: View>: View {
    let title: String
    let icon: String
    let detail: String
    @ViewBuilder var control: Control

    init(_ title: String, icon: String, detail: String, @ViewBuilder control: () -> Control) {
        self.title = title
        self.icon = icon
        self.detail = detail
        self.control = control()
    }

    var body: some View {
        Card(padding: Theme.gutter) {
            HStack(spacing: Theme.gap) {
                VStack(alignment: .leading, spacing: Theme.hair) {
                    HStack(spacing: Theme.gapTight) {
                        Image(systemName: icon).frame(width: Theme.iconColumn)  // each title starts at one place
                        Text(title)
                    }
                    .font(.boopHeading)
                    .accessibilityElement(children: .ignore).accessibilityLabel(title)
                    Text(detail).font(.body).foregroundStyle(Theme.inkSoft)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                control.frame(width: ActSize.controls, height: ActSize.control, alignment: .trailing)
            }
        }
    }
}
