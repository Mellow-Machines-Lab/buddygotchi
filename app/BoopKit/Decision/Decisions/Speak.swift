import MellowHarness

extension Decision {
    /// Whether the moment gets words at all: a sentence, a reflex or
    /// nothing (`Feelings.Speaking`). Asked where the writer writes the
    /// words, so its answer wakes the writer and sets no field of this Moment.
    static let speak = Decision(
        key: Feelings.Speaking.questionKey,
        asks: { at in at.now != nil && at.react.asksSpeak() ? Feelings.Speaking.question(name: at.name) : nil },
        rule: { call, q in
            guard let speak = call.speak, q.options.contains(where: { $0.name == speak.choice.rawValue }) else {
                return .sure(Feelings.Speaking.Choice.quiet.rawValue)
            }
            return Answer(choice: speak.choice.rawValue, probabilities: Dictionary(uniqueKeysWithValues: speak.p.map { ($0.key.rawValue, $0.value) }))
        },
        // Less sure, whether to speak is a coin toss.
        floor: 0.5)
}
