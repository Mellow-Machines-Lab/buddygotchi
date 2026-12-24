import MellowHarness

extension Decision {
    /// The mood Boop is left in: one of the pack's lasting moods, or the
    /// one it has. It's a state, not a Moment's field, so MellowHarness's
    /// `Choice` asks it and keeps the answer (`MoodOutput.choice`).
    /// The rule is the mood map's (`MoodRules`).
    static let mood = Decision(
        key: MoodOutput.outputName,
        asks: { _ in nil },
        rule: { call, q in q.first(of: call.moodTo + [call.mood]) })
}
