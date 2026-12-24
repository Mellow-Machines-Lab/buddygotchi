import MellowHarness

extension Decision {
    /// What Boop holds up on its sign, or nothing. The choices are lines
    /// of the pack's (`sign-lines/`) that fit the moment, so adding a line
    /// needs no code. Asked where there's one to pick: for what you said,
    /// at an idle check-in with something due (`IdleBeat`), at a special
    /// day's hello, as Boop tells its dream, and for a prompt that sounds like something.
    static let sign = Decision(key: Signs.questionKey, asks: signToPick, rule: { call, q in signByRule(call, q).map(Answer.sure) },
                               fills: { $1.sign = $0 },
                               // At a check-in a choice may be a note from Boop's memory.
                               rulesOnly: { _, page, _ in page.event.type == .checkIn })

    @Sendable private static func signToPick(_ at: Asking) -> Question? {
        let react = at.react, name = at.name
        func ask(_ text: String, about: String, judgeBy: String, _ options: [Option]) -> Question {
            Question(key: Signs.questionKey, text: text, about: about, judgeBy: judgeBy, options: options)
        }
        // What you said: a caption that fits, with the reply it's for.
        if let about = at.about, at.talk {
            let captions = react.replyCaptions(about, at.log)
            guard !captions.isEmpty else { return nil }
            return ask("Which sign does \(name) hold up with its reply? The one that answers what you said best, of those for the reply it makes. "
                           + "Your own words played back are the best of these, when they fit.",
                       about: "the words JUST HAPPENED quotes", judgeBy: "what the person said and meant, then PERSONALITY and MOOD",
                       [Option("facts", "With a status reply: the agents' facts, none of these.")]
                           + captions.map { Option($0.text, fitsReplies($0.replies)) })
        }
        // An idle check-in: the one thing that's due, held up or not.
        let forced = at.now == nil
        // The pack's manners say which moods hold up nothing here.
        let beats = react.beats(at.about, at.log, forced: forced).filter {
            forced || react.manners.way(.idle, [$0.kind.rawValue], mood: react.moodID(at.log)) != "nothing"
        }
        if !beats.isEmpty {
            return ask("Does \(name) hold this up now, or nothing? It's the one thing due, already timed for it (an hour apart at most), "
                           + "whatever face it makes or none: hold it up, unless the moment is wrong for it.",
                       about: "JUST HAPPENED, TRUE NOW and RECENTLY", judgeBy: "PERSONALITY and MOOD",
                       [Option("none", "Nothing, now and then: MOOD is cross or low and this is playful, or this isn't a quiet moment.")]
                           + beats.flatMap { beat in beat.signs.map { MomentOutput.option($0, for: beat, name: name) } })
        }
        // On Quiet a sign is held up only for a prompt that sounds like
        // something or says its name.
        let prompt = at.about.flatMap { $0.type == .prompt ? PromptReading(facts: $0.data) : nil }
        if react.talk() == .quiet, let prompt, prompt.named.isEmpty, prompt.tone == nil || prompt.tone == .calm { return nil }
        let captions = react.offered(at.now, at.log)
        guard !captions.isEmpty else { return nil }
        if let about = at.about, react.specialDay(about) != nil {
            return ask("It's a special day, and the first time \(name) sees you today. Does it hold up a sign for the day, or let the day go by?",
                       about: "the day, and how \(name) feels", judgeBy: "PERSONALITY and MOOD",
                       [Option("none", "No sign: the day doesn't suit MOOD.")] + captions.map { Option($0, "A sign for the day.") })
        }
        if let about = at.about, react.told(about) != nil {
            return ask("\(name) tells its dream. Which sign does it hold up? The one that fits what it dreamed of best, the person's part of it first.",
                       about: "the dream JUST HAPPENED tells", judgeBy: "the dream, then PERSONALITY and MOOD",
                       [Option("none", "No sign: none of these fits what it dreamed of.")] + captions.map { Option($0, "A sign for the dream.") })
        }
        return ask("If \(name) reacts, does it hold up a sign about your prompt, as PERSONALITY says? Your own words played back in \(name)'s way "
                       + "are the best of these, when they fit the face.",
                   about: "the JUST HAPPENED section", judgeBy: "PERSONALITY and MOOD, and how the person sounds",
                   [Option("none", "No sign: PERSONALITY gives this prompt none, or nothing in it is worth holding up.")]
                       + captions.map { Option($0, "A sign that says this.") })
    }

    /// Which replies a caption goes with, as its choice says it, and the
    /// rule's reading of that: change them together.
    private static func fitsReplies(_ replies: [String]) -> String {
        "With \(MomentOutput.article(replies[0])) \(replies.joined(separator: " or ")) reply"
            + (replies.contains("dunno") ? " (dunno, a huh to a question)." : ".")
    }
    private static func fits(_ caption: Option, _ reply: String) -> Bool {
        caption.what.contains(" \(reply) reply") || caption.what.contains(" \(reply) or")
    }

    /// The rule: a reply's line for the reply it makes (the agents'
    /// facts for a status), the idle beat held up, and a prompt's sign only when it sounds like
    /// something or says the name.
    private static func signByRule(_ call: RulesDecision.Call, _ q: Question) -> String? {
        let captions = q.options.filter { $0.name != "none" && $0.name != "facts" }
        let none = q.options.first { $0.name == "none" || $0.name == "facts" }?.name
        if q.options.contains(where: { $0.name == "facts" }) {
            guard let reply = call.read.reply, reply != "status" else { return "facts" }
            // A sorry is answered by the thanks reply's words, but no
            // thanks sign answers a sorry ("we rock", "yay!"): none.
            if call.read.slot == .wordsSorry { return none }
            let fits = captions.filter { Self.fits($0, reply) }
            return fits.isEmpty ? none : fits[Int(call.roll % UInt64(fits.count))].name
        }
        guard !captions.isEmpty else { return none }
        switch call.read.slot {
        case .prompt: return none
        default: return captions[Int(call.roll % UInt64(captions.count))].name
        }
    }
}
