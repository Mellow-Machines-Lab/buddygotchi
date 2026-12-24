import MellowHarness

extension Decision {
    /// How long Boop's line is. The choices are the lengths the moment has
    /// room for (`LineRoom.atMost`). Asked with the purpose. The rule says
    /// the most there's room for.
    static let length = Decision(
        key: "voice.length",
        asks: { at in
            guard at.react.offeredPurposes(at) != nil, let room = at.react.room(at) else { return nil }
            let what: [Length: String] = [.sound: "A sound, with no words.", .short: "A word or two.", .long: "A short sentence."]
            return Question(key: "voice.length", text: "How long is the line \(at.name) says?", about: "the JUST HAPPENED section",
                            judgeBy: "PERSONALITY and how big the moment is",
                            options: Length.allCases.filter { $0 <= room.atMost }.map { Option($0.name, what[$0] ?? "") })
        },
        rule: { _, q in q.options.last.map { .sure($0.name) } },
        fills: { choice, m in
            switch m.voice {
            case .nothing: break
            case .wanted(let purpose, _): m.voice = .wanted(purpose: purpose, length: Length(name: choice))
            default: m.voice = .wanted(purpose: nil, length: Length(name: choice))
            }
        })
}
