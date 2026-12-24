import MellowHarness

extension Decision {
    /// What Boop's line is for, or nothing: then the face is enough. The
    /// choices are the purposes that have a recording that is true now
    /// (`RecordingSearch.purposes`), so a line for a new purpose needs no
    /// code. Asked where a moment gets a line and there's a choice.
    static let purpose = Decision(
        key: "voice.purpose",
        asks: { at in
            guard let offered = at.react.offeredPurposes(at) else { return nil }
            return Question(key: "voice.purpose", text: "What is the line \(at.name) says for?", about: "the JUST HAPPENED section",
                            judgeBy: "PERSONALITY and MOOD",
                            options: [Option("nothing", "Say nothing: the face is enough.")] + offered.map { Option($0.rawValue, $0.what) })
        },
        rule: { call, q in
            let offered = q.options.compactMap { Purpose(rawValue: $0.name) }
            return purposeByRule(call.read.slot, among: offered, temperament: call.temperament, roll: call.roll).map { .sure($0.rawValue) }
        },
        fills: { choice, m in
            m.voice = choice == "nothing" ? .nothing : .wanted(purpose: Purpose(rawValue: choice), length: nil)
        })

    /// The rule: how likely each purpose is at `slot`, and a soul's
    /// `temperament` leans it.
    static func purposeByRule(_ slot: RulesDecision.Slot?, among offered: [Purpose], temperament: Temperament?, roll: UInt64) -> Purpose? {
        let usual: [Purpose: Int] = switch slot {
        case .doneVeryLong: [.relief: 4, .brag: 2, .cheer: 1, .tease: 1, .report: 1]
        case .doneVeryShort, .doneShort, .doneLong: [.cheer: 3, .brag: 2, .report: 2, .relief: 1, .tease: 1]
        case .checkFixed: [.relief: 3, .cheer: 2, .report: 2, .tease: 1]
        case .failed, .failedVeryLong, .checkFailing: [.complain: 3, .comfort: 2, .report: 2, .surprise: 1, .tease: 1]
        case .gaveUp: [.complain: 2, .comfort: 2, .report: 1]
        case .checkFailed: [.surprise: 2, .report: 1]
        default: [:]
        }
        let leaning: Set<Purpose> = switch temperament {
        case .gentle: [.comfort, .thanks, .relief]
        case .cheeky: [.tease, .brag]
        case .grumpy: [.complain, .report]
        case .provocative: [.brag, .tease, .complain]
        case nil: []
        }
        let weights = offered.map { (usual[$0] ?? 1) * (leaning.contains($0) ? 3 : 1) }
        guard !weights.isEmpty else { return nil }
        var left = Int(roll % UInt64(weights.reduce(0, +)))
        for (purpose, weight) in zip(offered, weights) {
            if left < weight { return purpose }
            left -= weight
        }
        return nil
    }
}
