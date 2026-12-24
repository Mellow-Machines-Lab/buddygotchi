import MellowHarness

extension Decision {
    /// The face Boop makes, or none: then there is no Moment. The choices
    /// are the pack's faces (`character.json`), and a meme's where the
    /// moment calls for one. The rule's face is picked as the event is
    /// read (`RulesDecision.faces`, coloured by the mood).
    static let face = Decision(
        key: MomentOutput.emotionKey,
        asks: { at in
            let name = at.name
            // What you said always gets a face.
            if at.talk {
                return Question(key: MomentOutput.emotionKey, text: "Which emotion does \(name) show at what you said? It always shows one.",
                                about: "the JUST HAPPENED section", judgeBy: "PERSONALITY and MOOD", options: at.react.pack.faces)
            }
            let none = Option("none", "Stay quiet: most check-ins where nothing has happened; nothing that just happened is worth a moment, "
                                  + "or RECENTLY shows \(name) still having the one it calls for, about the same thing (in progress).",
                              notFor: "Something new said to \(name), which always gets a moment of its own, even while one plays; "
                                  + "a turn that finished done or failed, which always gets a moment; "
                                  + "or anything PERSONALITY reacts to that \(name) isn't already doing.")
            return Question(key: MomentOutput.emotionKey,
                            text: "How should \(name) react to what just happened, if at all? A moment: it shows one emotion in this mood's way.",
                            about: "the JUST HAPPENED section", judgeBy: "PERSONALITY and MOOD",
                            options: [none] + at.react.pack.faces + (at.react.meme(at.about).map { [$0] } ?? []))
        },
        rule: { call, q in
            let names = q.options.map(\.name)
            return ([call.face, call.instead].compactMap { $0 }.first(where: names.contains)
                ?? (names.contains("none") ? "none" : names.first)).map(Answer.sure)
        },
        fills: { $1.mood = $0 })
}
