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
        rule: { call, q in q.first(of: [call.read.reply, "huh"]) },
        fills: { $1.reply = $0 },
        // Less sure, it's a guess, which would be shown as a huh.
        floor: MomentOutput.replyFloor,
        // How the agents do is a fact, and a hush is an order.
        rulesOnly: { _, _, call in ["status", MomentOutput.hushReply].contains(call.read.reply) })
}

/// What each reply means, and the line its word gets. A new reply is a row
/// in `replies`, one in `room` and a clip in the pack.
extension MomentOutput {
    /// What Boop replies to what you said on push-to-talk: what you meant,
    /// answered (`react.reply`). The board plays the pack's clip for it
    /// (`reply-<name>`, characters/CHARACTER.md §15), and the sign is the
    /// pack's line for it that answers what you said best (`sign-lines/replies.md`,
    /// `react.sign`), or for `status` the agents' facts (`StatusReply`).
    /// Yes and no are never about the agents, and never a promise:
    /// `status` answers a question about them from what the core knows, so
    /// the brain never guesses a fact, and a request is turned down.
    public static var replies: [Option] { replies(of: CharacterPack.active.name) }
    static func replies(of name: String) -> [Option] {
        let agents = "A question about the agents or their work, which is status."
        return [
            Option("yes", "Yes: agreeing, or yes to a question about \(name) itself (\"are you awake?\", \"are you okay?\"). It nods.",
                   notFor: agents + " Asking \(name) to do something, which is no."),
            Option("no", "No: disagreeing, no to a question about \(name) itself, or turning down something it's asked to do: a trick (\"roll over\", \"dance\"), \"go away\", or anything for an agent (\"tell claude yes\", \"approve it\"), which \(name) never does. It shakes its head.",
                   notFor: agents),
            Option("huh", "Huh: \(name) can't answer it: words that make no sense, are cut off or aren't meant for it, or a question it can't know, about the world, the weather or dinner. It shrugs, or tilts its head.",
                   notFor: agents + " A question about \(name) itself, which is yes or no."),
            Option("hello", "Hello: a greeting, even one that asks how it's going (\"hey, how's it going?\", \"what's up?\"), calling out for \(name) (\"where are you?\"), or you saying you're back. It waves.",
                   notFor: "Goodbye or good night, which is bye; a question about the agents' work, which is status."),
            Option("bye", "Bye: goodbye, good night, or you saying you're off for a while. It waves you off."),
            Option("thanks", "Thanks: something good or fond: praise or thanks for \(name) or the work (\"good job\", \"nice one\"), affection or making up (\"I love you\", \"you're cute\", \"sorry, \(name)\"), your good news (\"we shipped it\"), or wishing you luck. It puffs up, proud."),
            Option("ouch", "Ouch: rude words or an insult to \(name). It flinches."),
            Option("comfort", "Comfort: you sound tired, sad or stressed, or tell it bad news. It leans in close."),
            Option("hehe", "Hehe: a joke, teasing or something silly. It giggles."),
            Option("status", "Status: a question about the agents or their work: done yet, how long, how many are running, what they're doing (\"what are you doing?\" too, asked of \(name) at its desk), anyone need me, how's the work going, did it work, how long you've been at it. It holds up the answer on a sign, from what it knows.",
                   notFor: "A question about \(name) itself, which is yes, no or huh; a greeting, which is hello."),
            Option(hushReply, "Hush: asked to stop talking: \"shh\", \"be quiet\", \"shut up\", \"stop talking\". It zips its lips, and is quiet for half an hour.",
                   notFor: "Rude words that aren't asking for quiet, which is ouch."),
        ]
    }

    /// The room for the word of a reply to what you said, or of the wave
    /// at a lock: what each reply is for, and what you said that makes a
    /// line true, by the tags of the table's row (`steering/words.md`).
    func room(reply: String, tags: [String], night: Bool) -> LineRoom {
        let tags = Set(tags)
        let working = tags.contains("working") || tags.contains("waiting")
        var (purpose, facts): (Purpose, Set<Fact>) = switch reply {
        case "yes": (.yes, [.youSpoke])
        // Turning down what you asked it to do isn't answering a question.
        case "no": (.no, tags.contains("request") ? [.youSpoke, .requested] : [.youSpoke])
        // "Maybe" is an answer to a yes or no question, not to "what time is it?".
        case "dunno": (.unsure, tags.contains("maybe") ? [.youSpoke, .asked, .askedYesNo] : [.youSpoke, .asked])
        case Self.listenReply: (.yes, [.youTold])
        case "hello": (.greet, tags.contains("greet") ? [.greeted, .saidHi] : [.greeted])
        case "bye": (.greet, night || tags.contains("sleep") || (tags.contains("night") && !working) ? [.youLeave, .night] : [.youLeave])
        case "thanks" where tags.contains("luck"): (.cheer, [.luck])
        case "thanks" where tags.contains("holiday"): (.cheer, [.goodNews])
        case "thanks" where tags.contains("news"): (.cheer, tags.contains("shipped") ? [.goodNews, .shipped] : [.goodNews])
        case "thanks" where tags.contains("sorry"): (.thanks, [.sorry])
        case "thanks" where tags.contains("thanked"): (.thanks, [.thanked])
        case "thanks": (.thanks, tags.contains("loved") ? [.praised, .loved] : [.praised])
        case "comfort" where tags.contains("code"): (.complain, [.personFedUp])
        case "comfort": (.comfort, tags.contains("worn") ? [.personSad, .personWorn] : [.personSad])
        // Its own answer to what it is: a giggle, never "good one".
        case "hehe" where tags.contains("about"): (.tease, [.playful])
        case "hehe": (.tease, [.playful, .joked])
        case "ouch": (.complain, [.rude])
        case "status": (.report, working ? [.askedStatus, .agentsWork] : [.askedStatus])
        case Self.hushReply: (.report, [.hushed])
        default: (.unsure, [.youSpoke, .misheard])
        }
        if reply == "bye", tags.contains("evening") { facts.insert(.evening) }
        if sassy { facts.insert(.sassy) }
        return LineRoom(facts: facts, purpose: purpose, leads: reply != "status" && reply != Self.hushReply)
    }
}
