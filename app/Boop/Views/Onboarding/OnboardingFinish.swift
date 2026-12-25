import AgentHooks
import BoopKit
import SwiftUI

// Acts 6 to 8: the agents, a few small things, and the finale.

/// Act 6: which agents to watch, then a live hello from one of them, which
/// proves the hooks reach Boop, and a tour of the board.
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

    private var touring: Bool { model.heard != nil && model.tours }

    var body: some View {
        let words = words
        ActFrame(title: words.title, lead: words.lead, bar: bar) {
            if model.connected {
                hello
            } else if !model.detectedAgents.isEmpty {
                choose
            }
        }
    }

    private var words: (title: String, lead: String) {
        if model.connected {
            if let heard = model.heard {
                let name = Agent(rawValue: heard)?.displayName ?? which
                return ("Heard you!", "\(name) is connected. " + (touring ? "Have a look around." : "Click an agent I show you, and I’ll take you to it."))
            }
            return ("Say hi from your agent", "Open a new \(which) session, and ask it to list the files here.")
        }
        if model.detectedAgents.isEmpty {
            return ("No agents to watch yet", "I watch Claude Code and Codex, and neither is on this Mac. Connect one later, in Settings. Until then I’m still good company.")
        }
        return ("Which agents should I watch?", "I add my hooks to their settings file. Take them out any time, in Settings. I never approve, deny or block anything.")
    }

    /// The agent asked to say hi.
    private var which: String {
        Agent.allCases.first { app.setup.agents.contains($0) && app.installer.detected($0) }?.displayName ?? "Claude Code"
    }

    /// Why an agent couldn't be connected.
    private var errors: [String] {
        Agent.allCases.compactMap { agent in app.hookErrors[agent].map { "Couldn’t connect \(agent.displayName): \($0)" } }
    }

    private func line(_ words: String, trouble: Bool = false) -> some View {
        Text(words).font(.note).foregroundStyle(trouble ? Theme.clayInk : Theme.inkSoft)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: 500)
    }

    // MARK: Choosing

    @ViewBuilder private var choose: some View {
        if !model.showHooks {
            if !app.ownsHooks {
                line("This copy of Boop leaves the hooks to your everyday Boop. Connect only listens for the hello.")
            } else if !app.installer.clientInPlace {
                line(AppModel.clientMissing + " Then connect your agents in Settings.", trouble: true)
            }
            ForEach(errors, id: \.self) { line($0, trouble: true) }
            DeskRows {
                ForEach(Agent.allCases, id: \.self) { agentRow($0) }
                if app.ownsHooks { night }
            }
        }
        VStack(alignment: .leading, spacing: Theme.gapSnug) {
            Button {
                withAnimation(.boopSettle) { model.showHooks.toggle() }
            } label: {
                HStack(spacing: Theme.gapTight) {
                    Text("See exactly what gets added")
                    Image(systemName: model.showHooks ? "chevron.up" : "chevron.right").font(.system(size: 10, weight: .semibold))
                }
                .font(.note)
            }
            .buttonStyle(.quiet)
            .padding(.leading, -Theme.gapSnug)
            if model.showHooks { hooks }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The one thing Boop asks of your plan before you pick Lively: said,
    /// with its switch, where you say yes, not only in the panel.
    private var night: some View {
        let on = dreams ?? app.dreams
        return ActRow(title: "Learn at night", sub: on ? "Once a night, on your plan, your agent tells me what to remember. Never your code." : "Off. I learn nothing new at night.") {
            Toggle("Learn at night", isOn: Binding(get: { on }, set: { value in
                dreams = value
                app.change { $0.dreams = value }
            }))
            .toggleStyle(.boop).labelsHidden()
        }
    }

    /// An agent: found, with its switch; not found, said plainly, with no
    /// switch to fade.
    private func agentRow(_ agent: Agent) -> some View {
        let found = app.installer.detected(agent)
        let on = found && app.installer.clientInPlace && app.setup.agents.contains(agent)
        // Said before it's relied on: Settings says it too.
        let sub = !found ? "Not on this Mac" : agent == .codex && on ? "I see its work, questions and finishes, but not yet when it asks for your OK." : Additions(app.installer, agent).file
        return ActRow(title: agent.displayName, sub: sub) {
            if found {
                Toggle("Watch \(agent.displayName)", isOn: Binding(get: { on }, set: { value in
                    if value { app.setup.agents.insert(agent) } else { app.setup.agents.remove(agent) }
                }))
                .toggleStyle(.boop).labelsHidden()
                .disabled(!app.installer.clientInPlace)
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
                            .frame(maxWidth: 520, alignment: .leading)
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
                LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 16)
            }
        }
        .frame(height: 236)
        .background(Theme.well, in: RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
    }

    /// What the hooks are and what they promise, in words, before the
    /// entries themselves: the short of it first, so nobody has to scroll
    /// to the way out.
    static let whatHooksDo: [(title: String, words: String)] = [
        ("What I add",
         "Hooks: small notes your agent sends me as it works. One when a session starts or ends, when you send a prompt, when it "
            + "uses a tool, when it asks for your OK, and when it finishes. When I’m not running, your agent carries on as usual."),
        ("Where the notes go",
         "To me, here on this Mac. Other people’s Boops never see them."),
        ("When I use your plan",
         "Once a night, while I sleep, I ask your own Claude Code or Codex one question: what is worth remembering of your day. "
            + "It gets what your agents got done, by project, and what you said to me. Of your prompts to them, only what kind of thing you asked for, and a word like “still broken” that says how it’s going. No code. Settings has a switch for it. "
            + "Nothing else, unless you pick a personality for me: I ask you that later."),
        ("How to take it out",
         "Settings, then Agents, then Disconnect. Uninstall does it too. I keep a copy of each file before I change it, and your own hooks stay as they are."),
        ("What a note says",
         "Your prompt, your agent’s last reply, and a glimpse of each step: a command’s name, a file’s name, a word it searched for. "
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
                Text(agent.displayName).font(.bodyStrong)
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

    // MARK: The live hello

    /// How long a hello may take before the act says what could be wrong.
    private static let slowAfter: Duration = .seconds(45)

    private var hello: some View {
        VStack(spacing: Theme.gapMid) {
            ForEach(errors, id: \.self) { line($0, trouble: true) }
            if touring {
                tourSteps
            } else if model.heard == nil {
                line(slow ? "Nothing yet. It has to be a session you opened after you pressed Connect."
                    : "Sessions that are already open don’t know me yet.")
                    .task {
                        try? await Task.sleep(for: Self.slowAfter)
                        if !Task.isCancelled { slow = true }
                    }
                // Codex may hold a new hook till you've looked at it, and says so only there.
                if app.setup.agents.contains(.codex), app.installer.detected(.codex) {
                    line("Codex may want your OK on new hooks first. If I stay quiet, type /hooks in it and allow mine.")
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
        let due = model.tourDue, tap = model.onSimulator ? "Click" : "Tap"
        func step(_ step: Onboarding.Progress.Tour, _ title: String, _ detail: String) -> some View {
            ActRow(step: (step.rawValue + 1, model.tour.contains(step), due == step), title: title, sub: detail)
        }
        return DeskRows {
            step(.words, "Watch my screen", due == .words ? "It shows what your agent is doing. Nothing yet? Ask it to list the files here." : "It shows what your agent is doing.")
            step(.cheer, "\(tap) me when I cheer", due == .cheer && model.finishedThread == nil ? "When your agent finishes, I take you to it." : "Your agent finished. I take you to it.")
            step(.drawer, model.onSimulator ? "Drag up from the bottom of my screen" : "Swipe up from the bottom", "Every agent you have open is in there.")
            step(.row, "\(tap) an agent, then its name", "It opens right where it runs.")
        }
    }

    private var bar: ActBar {
        if model.connected {
            // Until an agent says hi, moving on is "later"; after, on a board
            // that tours, the tour comes first.
            // The tour waits on the board and the agent (a turn to finish,
            // the drawer), so it can always be skipped.
            let mayLeave = model.progress.mayLeaveAgents(tours: model.tours)
            let skip: (label: String, action: () -> Void)? = mayLeave ? nil : (label: "Skip the tour", action: { model.next() })
            return ActBar(model: model, next: model.heard == nil ? "I’ll try it later" : "Next", enabled: mayLeave, quiet: skip)
        } else if model.detectedAgents.isEmpty || !app.installer.clientInPlace {
            return ActBar(model: model)
        } else {
            return ActBar(model: model, next: "Connect", enabled: !app.setup.agents.isEmpty,
                          quiet: ("Not now", { model.next() })) { model.connectAgents() }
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

/// Act 7: opening at login, the volume, and the microphone, unless act 5's
/// push-to-talk had it allowed: a row each, and each skippable.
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
        ActFrame(title: "A few small things", bar: ActBar(model: model)) {
            DeskRows {
                login
                loudness
                if model.askMic { mic }
            }
        }
    }

    private var loudness: some View {
        let vol = volume ?? app.volume
        return ActRow(title: "How loud I am", sub: "All the way down, I’m silent.") {
            StepSlider(value: Binding(get: { vol }, set: { vol in
                volume = vol
                app.change { $0.volume = vol }
                OnboardingSound.enabled = vol > 0
            }), most: 10)
            .frame(width: 132)
            .accessibilityLabel("Volume")
        }
    }

    private var login: some View {
        let state = app.loginItemState
        let trouble: String? = app.loginItemError.map { "Couldn’t change it: \($0)" } ?? (state == .needsApproval ? "Allow me in System Settings, under General, Login Items." : nil)
        return ActRow(title: "Open when you log in", sub: trouble ?? (state == .unavailable ? "Only Boop.app can, and this copy runs from a terminal." : nil), trouble: trouble != nil) {
            if state == .needsApproval {
                Button("Open") { NSWorkspace.shared.open(LoginItem.settingsURL) }.buttonStyle(.deskSmall(.soft))
            } else if state != .unavailable {
                Toggle("Open when you log in", isOn: Binding(get: { state == .on }, set: {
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

    private var mic: some View {
        var refused = false
        if case .refused = model.mic { refused = true }
        return ActRow(title: "Talk to me", sub: micDetail, trouble: refused) {
            switch model.mic {
            case .notAsked: Button("Allow") { model.askForMic() }.buttonStyle(.deskSmall(.soft))
            case .asking: ProgressView().controlSize(.small)
            case .allowed: Image(systemName: "checkmark.circle.fill").font(.system(size: 18)).foregroundStyle(Theme.sageSignal).accessibilityLabel("Allowed")
            case .refused(let why):
                if let url = SpeechListener.settings(for: why) {
                    Button("Open") { NSWorkspace.shared.open(url) }.buttonStyle(.deskSmall(.soft))
                        .accessibilityLabel("Open Privacy & Security")
                }
            }
        }
    }

    private var micDetail: String {
        switch model.mic {
        case .refused(let why): why
        case .allowed: "Hold my button or press Talk, then speak."
        default: "macOS asks for the microphone and speech. Your voice stays on this Mac"
            + (app.status?.writerTools.isEmpty == false ? ". The words go only to your own Claude Code or Codex." : ", and so do the words.")
        }
    }
}

/// The last act: a celebration, on screen and on the board, the four ways
/// to reach Boop worth remembering, and off to the menu bar. Without a
/// board, the Mac's way of each.
struct FinaleAct: View {
    @ObservedObject var model: OnboardingModel

    var body: some View {
        ActFrame(title: "\(model.name) is all set!",
                 lead: model.onSimulator ? "Got the gadget later? Switch in Settings, under More." : "Want me quieter, renamed or gone? It’s all in Settings.",
                 bar: ActBar(model: model, next: "Let’s go!") { model.finish() }) {
            DeskRows {
                ForEach(tips, id: \.0) { title, does in
                    ActRow(title: title, height: Theme.row) { Text(does).font(.lead).foregroundStyle(Theme.inkSoft) }
                }
            }
        }
        .task { model.feed.reaction(Moment(anim: "task_complete", outcome: .success)) }
    }

    private var tips: [(String, String)] {
        let mac = model.onSimulator
        // Everyone finds the poke; nobody finds the drawer.
        let ways = !model.hasBoard ? [("Got my body?", "Plug it in, and I’ll find it"), ("Click Talk", "Ask me anything"), ("Amber? Click me", "See who’s waiting")]
            : [("Hold my button", "Ask me anything"), ("Amber, or cheering?", "\(mac ? "Click" : "Tap") me to go there"),
               model.tours ? (mac ? "Drag up" : "Swipe up", "See every agent") : ("\(mac ? "Click" : "Tap") my screen", "I poke back")]
        return ways + [("Up in the menu bar", "Talk and Settings")]
    }
}
