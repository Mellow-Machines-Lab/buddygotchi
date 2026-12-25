import AppKit
import BoopKit
import SwiftUI

/// Step 5: a celebration, on the screen and on the board, what's on and what
/// isn't, and the last two, on as well: the world, which starts only with
/// "Let's go!", and opening at login.
struct FinaleAct: View {
    @ObservedObject var model: OnboardingModel
    @ObservedObject var app: AppModel

    init(model: OnboardingModel) {
        self.model = model
        app = model.app
    }

    var body: some View {
        let on = on, off = off
        ActFrame(title: on.isEmpty ? "\(model.name) is ready!" : "\(model.name) is all set!",
                 lead: off.isEmpty ? "\(manner) Find me up in the menu bar." : "You can turn the rest on now, or later in Settings.",
                 bar: ActBar(model: model, next: "Let’s go!") { model.finish() }) {
            DeskRows {
                if !on.isEmpty {
                    ActRow(done: true, title: on.listed.capitalisedFirst,
                           sub: model.watches ? "Open a new agent session, and I’ll see it." : "It’s all in Settings, too.")
                }
                if !off.isEmpty {
                    ActRow(done: false, title: "Off for now", sub: off.listed.capitalisedFirst + ".") {
                        Button("Turn on") { model.go(.helps) }.buttonStyle(.deskSmall(.soft))
                    }
                }
                ActRow(done: model.world, title: "Meet other Boops",
                       sub: "They see my name, colour, level, time zone, counts and what I’m up to. Never you or your work. It starts when you press “Let’s go!”") {
                    Toggle("Meet other Boops", isOn: $model.world).toggleStyle(.boop).labelsHidden()
                }
                login
            }
        }
        .task { model.feed.reaction(Moment(anim: "task_complete", outcome: .success)) }
    }

    private var manner: String {
        guard app.isLively, let soul = model.souls.first(where: { $0.id == app.status?.settings.soul ?? Soul.defaultID }) else { return "I’m Standard." }
        return "I’m Lively, with the \(soul.name) personality."
    }

    private var on: [String] {
        [model.watches ? "watching your agents" : nil, model.works(OnboardingModel.day) ? "helping with your day" : nil,
         model.works([.talk]) ? "talking with you" : nil].compactMap(\.self)
    }

    /// What isn't on: a whole group by its name, else the part of it.
    private var off: [String] {
        let day = OnboardingModel.day.filter { !model.works([$0]) }.sorted()
        return (model.watches ? [] : ["agents"]) + (day.count == OnboardingModel.day.count ? ["your day"] : day.map(\.words))
            + (model.works([.talk]) ? [] : ["talking"])
    }

    @ViewBuilder private var login: some View {
        if app.ownsHooks, app.loginItemState != .unavailable {
            ActRow(done: model.login, title: "Open when you log in", sub: "I only watch while I’m open.") {
                Toggle("Open when you log in", isOn: $model.login).toggleStyle(.boop).labelsHidden()
            }
        }
    }
}
