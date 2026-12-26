import AgentHooks
import BoopKit
import SwiftUI

/// Step 4: what Boop does, in three rows, all on. Each has a page of its own
/// to pick within it. Next connects your agents and has macOS ask about the
/// rest, one at a time.
struct HelpsAct: View {
    @ObservedObject var model: OnboardingModel
    @ObservedObject var app: AppModel

    init(model: OnboardingModel) {
        self.model = model
        app = model.app
    }

    var body: some View {
        switch model.page {
        case nil: all
        case .agents: agents
        case .day: day
        case .talk: talk
        }
    }

    // MARK: The three

    private var all: some View {
        let refused = !model.refused.isEmpty || !model.agentErrors.isEmpty
        return ActFrame(title: "This is what I do",
                        lead: refused ? "The rest is on. You can change your mind now, or later in Settings."
                            : model.wants.isEmpty ? "Turn on what you’d like, now or later in Settings."
                            : (model.wants.count == OnboardingModel.Ask.allCases.count ? "It’s all on. " : "") + "Turn off what you don’t want, then macOS asks about a few.",
                        bar: ActBar(model: model, busy: model.asking != nil) { Task { await model.turnOn() } }) {
            DeskRows {
                agentsRow
                group("Help with your day", OnboardingModel.day, .day,
                      on: "\(list(OnboardingModel.day)). I only read them, and never change a thing.")
                group("Talk with you", [.talk], .talk,
                      on: model.lively ? "Ask me anything, and I answer. Your voice stays on this Mac."
                          : "Talk to me, and I answer in recorded words. Your voice stays on this Mac.")
            }
            .disabled(model.asking != nil)
        }
    }

    /// "Meetings, reminders and new mail": what's on of a group.
    private func list(_ group: Set<OnboardingModel.Ask>) -> String {
        model.wants.intersection(group).sorted().map(\.words).listed.capitalisedFirst
    }

    @ViewBuilder private var agentsRow: some View {
        let found = model.detectedAgents, on = found.filter { app.setup.agents.contains($0) }
        if found.isEmpty {
            ActRow(title: "Watch your agents", sub: "There’s no Claude Code or Codex on this Mac yet.") { GetOne() }
        } else if !app.installer.clientInPlace {
            ActRow(title: "Watch your agents", sub: AppModel.clientMissing, trouble: true)
        } else if !app.ownsHooks {
            ActRow(title: "Watch your agents", sub: "This copy leaves the hooks to your everyday Boop, and only listens.")
        } else {
            ActRow(title: "Watch your agents",
                   sub: model.agentErrors.first ?? (on.isEmpty ? "Off" : "\(on.map(\.displayName).listed). I only listen, and never approve or block anything."),
                   trouble: !model.agentErrors.isEmpty) {
                if !on.isEmpty { choose(.agents) }
                switched("Watch your agents", !on.isEmpty) { app.setup.agents = $0 ? Set(found) : [] }
            }
        }
    }

    private func group(_ title: String, _ asks: Set<OnboardingModel.Ask>, _ page: OnboardingModel.Page, on words: String) -> some View {
        let on = model.isOn(asks), refused = model.refused.filter { asks.contains($0.key) }
        let asking = model.asking.map(asks.contains) == true
        return ActRow(title: title, sub: !on ? "Off" : refused.isEmpty ? words : Self.why(refused), trouble: on && !refused.isEmpty) {
            if asking {
                Text("macOS is asking").font(.bodyStrong).foregroundStyle(Theme.ring).fixedSize()
            } else {
                if on, let fix = fix(refused) {
                    Button(fix.label, action: fix.go).buttonStyle(.deskSmall(.soft))
                } else if on {
                    choose(page)
                }
                switched(title, on) { model.set(asks, on: $0) }
            }
        }
    }

    private func choose(_ page: OnboardingModel.Page) -> some View {
        Button("Choose") { model.open(page) }.buttonStyle(.quiet).font(.note)
    }

    private func switched(_ title: String, _ on: Bool, set: @escaping (Bool) -> Void) -> some View {
        Toggle(title, isOn: Binding(get: { on }, set: { value in withAnimation(.boopSettle) { set(value) } }))
            .toggleStyle(.boop).labelsHidden()
    }

    /// What macOS or Apple Mail said no to, in a line.
    static func why(_ refused: [OnboardingModel.Ask: OnboardingModel.Answer]) -> String {
        let said = refused.filter { $0.value == .no }.keys.sorted()
        guard let first = said.first else { return "Open Apple Mail, so macOS can ask about it. Then press Next." }
        if first == .talk { return "I can’t hear you yet. You said no when macOS asked." }
        return "\(said.map(\.words).listed.capitalisedFirst) \(said == [.mail] ? "is" : "are") off. You said no when macOS asked."
    }

    /// Where a refusal is put right.
    private func fix(_ refused: [OnboardingModel.Ask: OnboardingModel.Answer]) -> (label: String, go: () -> Void)? {
        if let first = refused.filter({ $0.value == .no }).keys.min() { return ("Open Settings", { Outside.open(first.settings) }) }
        return refused[.mail] == .mailClosed ? ("Open Mail", { model.openMail() }) : nil
    }

    // MARK: Watch your agents

    private var agents: some View {
        ActFrame(title: "Watch your agents", lead: "Turn off what you don’t want.", bar: done) {
            if !model.showHooks { DeskRows { ForEach(Agent.allCases, id: \.self) { agentRow($0) } } }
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
    }

    private var done: ActBar { ActBar(model: model, next: "Done") { model.open(nil) } }

    /// An agent: found, with its switch; not found, said plainly.
    private func agentRow(_ agent: Agent) -> some View {
        let found = app.installer.detected(agent), on = found && app.setup.agents.contains(agent)
        // Said before it's relied on: Settings says it too.
        let sub = !found ? "Not on this Mac" : agent == .codex && on ? "I see its work, questions and finishes, but not yet when it asks for your OK." : "Found on this Mac"
        return ActRow(title: agent.displayName, sub: sub) {
            if found {
                switched("Watch \(agent.displayName)", on) { if $0 { app.setup.agents.insert(agent) } else { app.setup.agents.remove(agent) } }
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
         "Only when I’m Lively. Once a night, while I sleep, I ask your own Claude Code or Codex one question: what is worth remembering of your day. "
            + "It gets what your agents got done, by project, and what you said to me. Of your prompts to them, only what kind of thing you asked for, and a word like “still broken” that says how it’s going. No code. Settings has a switch for it. "
            + "And when I’m Lively, a small, fast model there writes my lines."),
        ("How to take it out",
         "Settings, then Agents, then Disconnect. Uninstall does it too. I keep a copy of each file before I change it, and your own hooks stay as they are."),
        ("What a note says",
         "Your prompt, your agent’s last reply, and a glimpse of each step: a command’s name, a file’s name, a word it searched for. "
            + "Anything shaped like a key is left out. The note itself goes nowhere else, unless I’m Lively: then short bits of it go to your own Claude Code or Codex. The newest glimpse shows on my screen, where anyone at your desk can read it."),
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

    // MARK: Help with your day

    private var day: some View {
        ActFrame(title: "Help with your day", lead: "macOS asks you about these after you press Next.", bar: done) {
            DeskRows {
                askRow(.meetings, "Meetings", "A heads-up a few minutes before.")
                askRow(.reminders, "Reminders", "When one is due.")
                askRow(.mail, "New mail", "When it lands in Apple Mail.")
            }
        }
    }

    private func askRow(_ ask: OnboardingModel.Ask, _ title: String, _ sub: String) -> some View {
        ActRow(title: title, sub: sub) { switched(title, model.wants.contains(ask)) { model.set([ask], on: $0) } }
    }

    // MARK: Talk with you

    /// It speaks from its gadget, or with none from the Mac. Your own speech
    /// key is for saying the lines it makes up, and nothing needs it.
    private var talk: some View {
        let loud = app.volume > 0
        return ActFrame(title: "Talk with you", lead: "macOS asks you about the microphone after you press Next.", bar: done) {
            DeskRows {
                askRow(.talk, "Listen to you", "Ask me anything. Your voice stays on this Mac.")
                ActRow(title: "Speak out loud",
                       sub: model.lively ? "From my gadget, or this Mac without one. With an ElevenLabs key, I say my own lines too."
                           : "From my gadget, or this Mac without one.") {
                    if model.lively, loud, !model.addingKey {
                        Button(app.hasSpeechKey ? "Change key" : "Add a key") { withAnimation(.boopSettle) { model.addingKey = true } }
                            .buttonStyle(.deskSmall(.soft))
                    }
                    switched("Speak out loud", loud) { on in
                        app.change { $0.volume = on ? AppSettings().volume : 0 }
                        OnboardingSound.enabled = on
                    }
                }
            }
            if model.lively, loud, model.addingKey {
                KeyField(docs: AppModel.speechKeys, read: app.readSpeechKey, save: app.saveSpeechKey)
            }
        }
    }
}

/// No agent tool here: where to get one, either of the two.
struct GetOne: View {
    var body: some View {
        Menu("Get one") {
            ForEach(WriterTool.allCases, id: \.self) { tool in Button(tool.title) { Outside.open(tool.home) } }
        }
        .menuStyle(.button)
        .buttonStyle(.deskSmall(.soft))
        .menuIndicator(.hidden)
        .fixedSize()
    }
}

extension OnboardingModel.Ask: Comparable {
    static func < (a: Self, b: Self) -> Bool { allCases.firstIndex(of: a)! < allCases.firstIndex(of: b)! }

    /// It, in a list.
    var words: String {
        switch self {
        case .meetings: "meetings"
        case .reminders: "reminders"
        case .mail: "new mail"
        case .talk: "talking"
        }
    }

    /// Where macOS lets you change your mind.
    var settings: URL {
        let pane = switch self {
        case .meetings: "Privacy_Calendars"
        case .reminders: "Privacy_Reminders"
        case .mail: "Privacy_Automation"
        case .talk: SpeechListener.micRefused ? "Privacy_Microphone" : "Privacy_SpeechRecognition"
        }
        return URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")!
    }
}

extension [String] {
    /// "a", "a and b", "a, b and c".
    var listed: String {
        count < 2 ? first ?? "" : dropLast().joined(separator: ", ") + " and " + last!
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
