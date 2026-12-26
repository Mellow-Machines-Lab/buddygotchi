import MellowHarness

extension Decision {
    /// Which touch Boop asks of you, or none (`Actions`). Asked only where
    /// the rules would let an ask through now, so a spent day or a call
    /// asks no model anything. The rule is the feelings' pick, else the
    /// first on offer, the table's (`Actions.offered`). Its field, the
    /// invite, waits for the day's ledger (`MomentOutput.invite`), so the
    /// Moment's own rules set it.
    static let ask = Decision(
        key: Actions.questionKey,
        asks: { at in
            guard !at.talk else { return nil }
            let react = at.react
            let facts = at.about.flatMap { react.line($0)?.facts } ?? [:]
            guard let inviting = react.inviting,
                  let skit = react.point(at.about, facts: facts, musing: { react.beats(at.about, at.log, forced: at.now == nil).first?.kind == .musing }),
                  let ledger = react.mayInvite(skit, facts: facts, mood: react.moodID(at.log)), case .asks = ledger.asking(skit, label: { _ in nil }, xp: nil) else { return nil }
            return Actions.question(at: skit, mood: react.moodID(at.log) ?? react.pack.defaultMood, newAsks: inviting.newAsks(),
                                    busy: inviting.busy(at.log.now), name: at.name)
        },
        rule: { call, q in
            guard let felt = call.asked(of: q) else { return q.options.first.map { .sure($0.name) } }
            // A feeling that isn't strong only shows: no ask.
            if felt.step == .show, q.options.contains(where: { $0.name == Actions.none }) { return .sure(Actions.none) }
            return Answer(choice: felt.ask.choice, probabilities: felt.ask.p)
        },
        // How hard it asks: a stronger feeling offers.
        adds: { call, q, answer in
            guard answer.choice != Actions.none, let felt = call.asked(of: q) else { return [:] }
            return [RulesDecision.askKey: .sure(felt.step.rawValue)]
        },
        // Whether now is a time to ask you anything is the rules' to say.
        // Another model only picks which ask.
        rulesOnly: { q, _, call in call.asked(of: q).map { $0.step == .show || $0.ask.choice == Actions.none } ?? false })
}
