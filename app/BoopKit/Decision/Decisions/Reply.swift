import MellowHarness

extension Decision {
    /// What Boop answers your words with: its body's reply and a sign,
    /// never words of its own. Asked only of what you said. The rule reads
    /// the words (`RulesDecision.Words`); with no match it's a `huh`.
    static let reply = Decision(
        key: MomentOutput.replyKey,
        asks: { at in
            guard at.talk else { return nil }
            return Question(key: MomentOutput.replyKey,
                            text: "What does \(at.name) reply to what you said? It answers what you meant with its body and a sign, never with words of its own.",
                            about: "the words JUST HAPPENED quotes", judgeBy: "what the person meant, then PERSONALITY and MOOD",
                            options: MomentOutput.replies(of: at.name))
        },
        rule: { call, q in
            let names = q.options.map(\.name)
            return (call.read.reply.flatMap { names.contains($0) ? $0 : nil } ?? (names.contains("huh") ? "huh" : names.first)).map(Answer.sure)
        },
        fills: { $1.reply = $0 })
}
