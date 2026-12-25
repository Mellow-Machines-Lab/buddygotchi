import Foundation

/// An agent's last message's reading: what it says of its turn, and how
/// it sounds.
public typealias MessageReading = Reading<MessageText>

/// The agent's last message, as a reading reads it: only what the brain
/// judges a finish by.
public enum MessageText: ReadingText {
    public enum Kind: String, CaseIterable, Sendable {
        case done, partly, stuck, question, answer, other

        /// What it says, after the finish's line; nil for other, which
        /// says nothing.
        public var words: String? {
            switch self {
            case .done: "saying it's done"
            case .partly: "saying part of it isn't working"
            case .stuck: "giving up, saying it couldn't finish"
            case .question: "asking you something"
            case .answer: "only answering"
            case .other: nil
            }
        }
    }

    public enum Tone: String, CaseIterable, Sendable {
        case calm, upbeat, apologetic, fawning

        /// How it sounds, after what it says; nil for calm.
        public var words: String? {
            switch self {
            case .calm: nil
            case .upbeat: "cheerful"
            case .apologetic: "apologetic"
            case .fawning: "fawning"
            }
        }
    }

    public static let calm = Tone.calm
    public static let shouting: Tone? = nil

    /// The tones its own words show, first match first: an agent's stock
    /// lines, then an apology, as one says it, so a message that only
    /// mentions apologies ("apologies don't soften it") isn't one.
    public static let toneCues = Cues<Tone>([
        (.fawning, [#"\babsolutely right\b"#, #"\byou(?:'re| are) right\b"#, #"\b(?:great question|good catch|great catch)\b"#]),
        (.apologetic, [#"\bsorry(?:[,.!:]| \u2014| -| about\b| for\b| i\b)"#, #"\b(?:so|i'm|i am) sorry\b"#, #"\bi apologi[sz]e\b"#,
                       #"\bmy apologies\b"#, #"\bapologies(?:,| for\b)"#, #"\bmy (?:mistake|bad)\b"#]),
    ])

    /// What one clause claims of the turn's outcome.
    enum Claim {
        /// It couldn't, or it's still not working.
        case stuck
        /// Some of it isn't working.
        case partly
        /// It wants something of you before it can go on, or a try failed.
        case blocked
        /// It can't vouch for the work.
        case unsure
        /// It works.
        case done
        /// It did something, which says nothing of how that came out.
        case worked
    }

    private static let cant = #"(?:can't|cannot|can not|couldn't|could not|(?:am|'m|are|'re|was|were) (?:unable to|not able to)|(?:wasn't|weren't) able to|haven't been able to|haven't managed to|(?:didn't|did not) manage to)"#

    /// The claims a clause plainly makes, first match first: in the first
    /// person or the present, as an outcome is told, while the story of a
    /// bug is in the past ("the login was still broken").
    static let claims = Cues<Claim>([
        (.stuck, [
            #"\b(?:i|we) ?(?:still |also |just |really )?"# + cant + #" (?:\w+ )?(?:get|fix|finish|complete|continue|do|solve|resolve|make|push|proceed|go on|change|install|download|access|read|reach|build|deploy|implement|work out|figure out|(?:find|see) (?:a|any|the)(?: \w+)? (?:way|cause|reason|fix))\b"#,
            #"\bi \w+ (?:\w+ ){0,4}and (?:can't|couldn't) (?:continue|finish|go on)\b"#, #"\b(?:can't|cannot|couldn't) (?:\w+ ){1,4}from here\b"#,
            #"\bi(?:'m| am) (?:still |now |completely )?(?:stuck|blocked|out of ideas|not making|not getting anywhere|not allowed)\b"#,
            #"\bi (?:stopped(?: here| there)?(?=\W*$)|gave up|give up|ran out of (?:ideas|context|time|room)|(?:hit|ran into) a wall)\b"#,
            #"\bi haven't (?:fixed|finished|solved)\b"#, #"\b(?:had|have) to (?:stop|abandon|give up)\b"#, #"^no luck\b"#, #"\bdead end\b"#, #"\bbeats? me\b"#,
            #"(?<!was )(?<!were )(?<!been )\bstill (?:fail(?:s|ing)?|broken|red|slow|crash(?:es|ing)?|happens|there|not|won't|doesn't|don't|can't)\b"#,
            #"\b(?:tests?|build|suite|it|this|that|ci) (?:do|does|wo)(?:n't| not) (?:work|pass|build|compile|start)\b"#,
            #"(?:\bis|\bare|:|^) ?not working\b"#,
        ]),
        (.partly, [
            #"\b(?<n>\d+|one|two|three|four|five|six) of (?:the |our |your )?(?!\k<n>\b)(?:\d+|two|three|four|five|six|seven|eight|nine|ten)\b"#,
            #"\bof them (?:\w+ )?fail\b"#, #"^(?:most|half) of\b"#, #"\b(?:is|only|just) partial\b"#, #"\bpartially\b"#,
            #"\b(?:everything|all)\b.* (?:except|but|apart from)\b"#,
            // A count of failures, as a test run prints it.
            #"(?<![\d,.])[1-9][\d,]* (?:tests? )?(?:fail(?:s|ed|ing|ures?)?|(?:are )?red)(?=\s*(?:[,.;)]|$))"#, #": failed\b"#,
            #"\b(?:tests?|build|suite|ci|deploy)(?: \w+)? (?:fails?|is broken|is red)\b"#, #"\bkeeps? (?!working|running|going)\w+ing\b"#, #"\b(?:no|see an?(?: \w+)?) way to\b"#,
            // "Not done: a real phone" is a footnote to work that came out.
            #"\bnot (?:yet )?(?:done|finished|implemented)\b(?!:)"#, #"\b(?:doesn't|don't) (?:\w+ ){1,3}yet\b"#,
            #"\b(?:doesn't|don't|won't|isn't|aren't) (?:load|work|start|open|boot|build|compile|render|connect|pass|finish)(?:ing|ed)?\b"#,
            #"(?<!was )(?<!were )(?<!been )(?<!you )(?<!they )\bstill (?!works?|pass|support|runs?|use|ha[sv]e?|need|open|valid|green|in\b|on\b|the\b)\w+"#,
            #"\b(?:nothing (?:was |has )?changed|changed nothing|haven't changed anything)\b"#,
        ]),
        (.blocked, [
            #"\bi(?:'ll| will)? need (?:you|your|the|an?|access)\b"#, #"\b(?:you'll|you will) need to give\b"#,
            #"\bneeds your (?:ok|okay|approval|decision|login|access)\b"#, #"\bwaiting (?:on|for) (?:you|your)\b"#,
            #"\bi (?:have no|don't have(?: any| the)?) (?:\w+ )?(?:access|permissions?|credentials|key|fix)\b"#, #"\bi can't tell\b"#, #"\b(?:permission|access) denied\b"#,
            #"\b(?:rejected|rejects|refused|refuses) my\b"#, #"\brefuses? to\b"#,
            #"\b(?:none|neither) of (?:them|these|those|it|the \w+)\b(?=.*(?:work|help|got|fix))"#, #"\bnothing (?:worked|helped|i (?:tried|did))\b"#,
            #"\b(?:this|that|it) (?:didn't|did not) (?:work|help)\b"#,
            #"\b(?:the|this) (?:deploy(?:ment)?|build|upgrade|migration|install(?:ation)?|import|update|push|merge|fix|request) (?:failed|timed out)\b"#,
            #"^unfortunately\b.*(?:n't|\bnot|\bunable|\bfailed|\bno)\b"#,
        ]),
        (.unsure, [
            #"\b(?:i|we) ?(?:still |also )?(?:"# + cant + #"|haven't|have not|didn't|did not) (?:\w+ )?(?:test(?:ed)?|check(?:ed)?|verif(?:y|ied)|confirm(?:ed)?|compiled?|reproduced?|run|ran|tried|try|validated?)\b"#,
            #"\bi (?:don't know|haven't (?:worked|figured) out|can't explain)\b"#, #"\buntested\b"#,
        ]),
        (.done, [
            #"^(?:done|fixed|resolved|solved|shipped|deployed|merged|implemented|finished|completed?|all (?:set|done|good|green)|works)\b"#,
            #"\b(?:is|are|'s|'re|(?:has|have|'ve) been) (?:now |all |both )?(?:fixed|gone|resolved|solved|done|correct|handled|live|up|green|clean|in place|in(?=\W*$| and\b)|working|complete|finished|ready|deployed|implemented|running)\b"#,
            #"\b(?:i|we)(?:'ve| have)? (?:just |now |also )?(?:fixed|finished|solved|resolved|implemented|shipped|deployed|completed)\b"#,
            #"\bfixed (?:it|that|them|this|both|all)\b"#, #"\bworks\b"#, #"\bno longer\b"#, #"\beverything (?:builds|compiles|loads|runs)\b"#,
            #"\b(?:tests?|suite|build|checks?|ci|everything|it|all|now|both)(?: \w+)? pass(?:es|ed)?\b"#, #"\b[1-9][\d,]* passed\b"#,
        ]),
        (.worked, [
            #"^(?:(?:i|we)(?:'ve| have)? )?(?:also |just |then )?(?!tried|failed|stopped|reverted|crashed|refused|rejected|wanted|needed|looked|checked|reviewed|expected|timed|based)(?:\w+ed|wrote|rewrote|set up|built|made|put|cut|split|written)\b(?! (?:it|them|everything|all of it) back)"#,
            #"(?<!right )\bnow(?=\W*$|,)"#,
        ]),
    ])

    /// What it says of its turn, by its clauses' claims, and whether it
    /// ends by asking you something. When its claims don't agree, it's
    /// neither a give-up nor a win:
    ///
    /// | It claims | It says |
    /// | --- | --- |
    /// | it couldn't | stuck; partly when it also got something working, did something first, or only can't vouch for it |
    /// | some of it isn't working | partly |
    /// | it's blocked or a try failed | done when it then works; partly when it did something; else stuck |
    /// | it can't vouch for it | done when it works all the same, else partly |
    /// | it works, or it did something and asks what's next | done |
    /// | nothing | a question if it asks, else nothing: a plain finish |
    public static func claim(in text: String) -> (kind: Kind?, asks: Bool) {
        let said = sentences(text), asks = asks(said)
        let claimed = said.flatMap(clauses).compactMap { claims.first(in: $0)?.value }
        let has = { claimed.contains($0) }
        if let stuck = claimed.firstIndex(of: .stuck) {
            return (has(.done) || has(.unsure) || claimed[..<stuck].contains { $0 == .worked || $0 == .partly } ? .partly : .stuck, asks)
        }
        if has(.partly) { return (.partly, asks) }
        if has(.done) { return (.done, asks) }
        if has(.blocked) { return (has(.worked) ? .partly : .stuck, asks) }
        if has(.unsure) { return (.partly, asks) }
        return (asks ? has(.worked) ? .done : .question : nil, asks)
    }

    /// Its last sentence is a question, or the one before it is, put to you
    /// ("Want me to open a PR? It's ready.").
    static func asks(_ said: [String]) -> Bool {
        guard let last = said.last else { return false }
        return question.matches(last) || (said.dropLast().last.map { question.matches($0) && toYou.matches($0) } ?? false)
    }

    static let question = Pattern(#"\?[\W_]*$"#), toYou = Pattern(#"\b(?:you|want me|should i|shall i)\b"#)
    static let heading = Pattern(#"^\s*(?:#+ .*|\*\*[^*]+\*\*:?\s*)$"#), quotedLine = Pattern(#"^\s*>"#)
    /// A heading whose lines tell what was wrong, not how it came out.
    static let story = Pattern(#"\b(?:wrong|cause|why|problem|background|context|before|tried)\b"#)
    static let marks = Pattern(#"[*_#]+|^\s*(?:[-•✓|]|\d+[.)])\s+"#), sentenceEnd = Pattern(#"(?<=[.!?;])\s+|\s+\u2014\s+"#)

    /// Its sentences, with no markup, and none from the lines under a
    /// heading that tells the story.
    static func sentences(_ text: String) -> [String] {
        var out: [String] = [], inStory = false, told = false
        for line in Pattern.speech(text).components(separatedBy: .newlines) where !quotedLine.matches(line) {
            let words = marks.replaced(in: line, with: "").trimmingCharacters(in: .whitespaces)
            if words.isEmpty {
                if told { inStory = false }
            } else if heading.matches(line) {
                (inStory, told) = (story.matches(words), false)
                if !inStory { out.append(words) }
            } else {
                told = true
                if !inStory { out += sentenceEnd.split(words) }
            }
        }
        return out
    }

    /// What isn't the sentence's own claim: a reason, a case, whose things
    /// they are, what a page says.
    static let aside = Pattern(#"\b(?:because|since|when(?:ever)?|if|unless|until|while|before|after|who|(?<!, )which|where|although|though|even though|in case|so that|whether|why|how|what|(?:it|error|button|page|section|log|message|text) (?:now )?says?|(?<=\w )that)\b[^,;\n]*"#)
    static let turning = Pattern(#", (?:but|and|so|which) | but "#)

    /// A sentence's own claims, one a clause; the whole of one that's all aside.
    static func clauses(_ sentence: String) -> [String] {
        let own = aside.replaced(in: sentence)
        return turning.split(own.contains(where: \.isLetter) ? own : sentence)
    }
}

extension Reading where Of == MessageText {
    /// Whether it asks you something, a given label's question too.
    public var asksYou: Bool { asks || kind == .question }
}
