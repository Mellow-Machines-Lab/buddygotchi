import Foundation

/// An agent's last message's reading: what it says of its turn, and how
/// it sounds.
public typealias MessageReading = Reading<MessageText>

/// The agent's last message, as a reading reads it: only what the brain
/// judges a finish by.
public enum MessageText: ReadingText {
    public enum Kind: String, CaseIterable, Sendable {
        case done, partly, stuck, question, answer, other

        /// What it says, after the finish's line; nil for other: it did
        /// something, and says nothing of how that came out.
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
        /// It wants something of you before it can go on.
        case waits
        /// A try failed.
        case blocked
        /// It can't vouch for the work.
        case unsure
        /// It works.
        case done
        /// It did something, which says nothing of how that came out.
        case worked
    }

    private static let cant = #"(?:can't|cannot|can not|couldn't|could not|(?:am|'m|are|'re|was|were) (?:unable to|not able to)|(?:wasn't|weren't) able to|haven't been able to|haven't managed to|(?:didn't|did not) manage to)"#

    /// What it is for something to be wrong with a thing now. "Still" and
    /// "yet" tell trouble only beside one of these: an agent says "clicking
    /// outside still closes it" of what it didn't break.
    private static let trouble = #"(?:overlap\w*|missing|flicker\w*|jumps?|jitter\w*|leak\w*|grow(?:s|ing)?|wrong|blank|empty|lag(?:s|gy)?|freez\w*|hang(?:s|ing)?|stutter\w*|drops?|los(?:es|ing)|tim(?:es?|ing) out|errors?|warns?|throw(?:s|ing)?|breaks?|duplicat\w*|disappear\w*|flaky|unfinished|incomplete|unclear|unsolved|left|to do|too \w+|looking|investigating|digging|working on)"#
    /// The steps that come after the work, which leave none of it undone.
    private static let later = #"(?:deployed|merged|pushed|committed|released|published|shipped|live|public|enabled|on (?:main|production|staging))\b"#
    /// Another device than this one: work not tried there is still done.
    private static let elsewhere = #"\b(?:on|in|with) (?:an? |the |any |my |your |real |actual |physical |older? )*(?:devices?|phones?|iphones?|ipads?|android|tablets?|windows|mac(?:os)?|linux|ios|safari|firefox|edge|chrome|browsers?|screen readers?)\b"#
    private static let number = #"(?:\d+|one|two|three|four|five|six|seven|eight|nine|ten|some|several|a few)"#

    /// The claims a clause plainly makes, first match first: in the first
    /// person or the present, as an outcome is told, while the story of a
    /// bug is in the past ("the login was still broken").
    static let claims = Cues<Claim>([
        (.stuck, [
            #"(?:\b(?:i|we) ?(?:still |also |just |really )?|^)"# + cant + #" (?:\w+ )?(?:get|fix|finish|complete|continue|do|solve|resolve|make|push|proceed|go on|go (?:any )?further|change|download|access|read|reach|build|deploy|implement|apply|merge|locate|install|work out|figure out|(?:find|see) (?:a|any|the)(?: \w+)? (?:way|cause|reason|fix|leak|bug|problem|issue|source|culprit))\b"#,
            #"\bi \w+ (?:\w+ ){0,4}and (?:can't|couldn't) (?:continue|finish|go on)\b"#, #"\b(?:can't|cannot|couldn't) (?:\w+ ){1,4}from here\b"#,
            #"\bi(?:'m| am) (?:still |now |completely )?(?:stuck|blocked|out of ideas|not making|not getting anywhere|not allowed|(?:going to stop|stopping) here|giving up|stumped|going (?:round )?in circles)\b"#,
            #"\bi(?:'ve| have)? (?:stopped(?: here| there)?(?=\W*$)|gave up|give up|(?:hit|ran into) a wall)\b"#,
            #"\bi(?:'ve| have)? (?:ran|run) out of (?:ideas|things|options|context|time|room)\b"#, #"^(?:this|it) isn't working\b"#,
            #"\bi haven't (?:fixed|finished|solved)\b"#, #"\b(?:had|have) to (?:stop|abandon|give up)\b"#, #"^(?:still |sorry, )?no luck\b"#, #"\bdead end\b"#, #"\bbeats? me\b"#,
            #"(?<!was )(?<!were )(?<!been )\bstill (?:fail(?:s|ing)?|broken|red|slow|crash(?:es|ing)?|happens|there|not|won't|doesn't|don't|can't)\b"#,
            #"\b(?:tests?|build|suite|it|this|that|ci) (?:do|does|wo)(?:n't| not) (?:work|pass|build|compile|start)\b(?! (?:on|in|for|with|at|when)\b|.*\byet\b)"#,
            #"(?:\bis|\bare|:|^) ?not working\b"#, #"^nothing was (?:uploaded|sent|saved)(?=\W*$)"#,
            #"\bstill (?:exits|returns|shows|throws) (?:with )?(?:an? |the (?:same|old) )?(?:code|error|exception|[45]\d\d)\b"#,
        ]),
        (.partly, [
            // "4 of the 5 pass", and not "one of the three was unused".
            #"^(?=.*\b(?:pass(?:es|ed|ing)?|works?|done|fail(?:s|ed|ing)?|green|red|ran|(?!unused)\w+ed)\b)(?!.*\b(?:was|were)\b).*\b(?<n>\d+|one|two|three|four|five|six) of (?:the |our |your )?(?!\k<n>\b)(?:\d+|two|three|four|five|six|seven|eight|nine|ten)\b"#,
            #"\bof them (?:\w+ )?fail\b"#, #"^(?:most|half) of\b.*\b(?:works?|pass(?:es)?|(?:is|are) (?:\w+ed|done|in|there|on))\b"#,
            #"\b(?:is|only|just) partial\b"#, #"\bpartially\b"#, #"(?<!failed )\bhalfway\b(?! (?:down|up|through))"#, #"\b(?:mostly|almost|nearly|half) (?:done|there|finished|work(?:s|ing))\b"#,
            #"(?<!allows )(?<!blocks )\b(?:everything|all|every \w+)\b.* (?:except|but|apart from)\b"#,
            #"\bi (?:still )?(?:don't have|can't find|couldn't find|haven't found|haven't been able to find)(?=\W*$)"#, #"\bi haven't (?:\w+ed(?=\W*$)|(?:worked|figured|found) out\b)"#, #"\bi still (?:have|need) to\b"#, #"\bi(?:'ve| have) (?:only )?started (?:on|with)\b"#, #"\b(?:is|are) next(?=\W*$)"#,
            #"\b"# + number + #" (?:tests? )?(?:is|are) skipped\b"#, #"\bstopped (?:short|before)\b"#,
            #"\b(?:hasn't|haven't|didn't|doesn't) (?:improved?|help(?:ed)?)\b"#, #"\b(?:is|are|got) worse\b"#, #"\b(?:is|are) (?:still )?(?:only |just )?a (?:[\w-]+ )?(?:stub|placeholder)\b"#,
            #"\b(?:can't|cannot|couldn't|could not) reproduce (?:it|this|that|the \w+)(?=\W*$| (?:yet|here|locally)\b)"#,
            #"\b(?:one|version|half) (?:crashes|fails|hangs|is waiting)\b"#, #"\bfrom \d+ (?:\w+ )?(?:failing|failures|errors)(?: \w+)? to (?!0\b|zero|none)"#,
            // What's left: "the other two time out", "14 are left".
            #"^(?:the )?(?:others?(?: \w+)?|rest|last (?:one|two|three)|remaining \w+)\b.*(?:\bfails?\b|\btimes? out\b|n't\b(?! (?:need|change|touch))|\bnot\b|\bneeds?\b|\bmissing\b)"#,
            #"(?<!nothing )(?<!none )\b(?:is|are) (?:still )?left(?=\W*$|,| (?:to|for|over)\b)"#, #"\b(?:one|only|last) (?:\w+ )?(?:thing|piece|part|bit) (?:that's )?(?:missing|left)\b"#,
            // A count of failures, as a test run prints it.
            #"(?<![\d,.])[1-9][\d,]* (?:tests? )?(?:fail(?:s|ed|ing|ures?)?|(?:are )?red)(?=\s*(?:[,.;)]|$))"#, #": failed\b"#,
            #"\b(?:finished|ran|completed|ended|builds?|imported) with (?!no |zero |0 )(?:\w+ )?errors?\b"#,
            #"(?<!your )\b(?:tests?|build|suite|ci|deploy|checks?)(?: (?!can|could|may|might|should|would|will|to|never)\w+)? (?:fails?|(?:is|are) (?:still )?(?:broken|red|failing))\b"#, #"\bit (?:only |sometimes )?fails with\b"#, #"^(?:the )?\w+ (?:only |sometimes )?fails (?:on|in|for|at)\b"#, #"\bruns out of (?:memory|space|time)\b"#,
            #"\bkeeps? (?:failing|crashing|hanging|timing|returning|throwing|getting|dropping|breaking|flickering|disconnecting|losing)\b"#, #"\b(?:no|see an?(?: \w+)?) way to\b"#,
            // "Not done: a real phone" is a footnote to work that came out.
            #"(?:\bnot|\b(?:is|are)n't) (?:yet )?(?:quite |fully )?(?:done|finished|implemented|ready|complete|hooked up|wired up|in place)\b(?!:)"#,
            #"\b(?:doesn't|don't|won't|isn't|aren't|not|haven't|hasn't|wouldn't) (?!"# + later + #")(?:\w+ ){0,4}yet\b"#, #"\bno \w+ yet\b"#,
            #"\b(?:is|are|does|do) not(?=\W*$|:)"#, #"\b(?:doesn't|don't|isn't|aren't)(?=\W*$)"#,
            #"\b(?:doesn't|don't|won't|isn't|aren't) (?:load|work|start|open|boot|build|compile|render|connect|pass|finish|play|sav|respond|updat|show up|appear)(?:e|ing|ed)?\b(?!.*\b(?:any ?more|any longer|twice|again)\b)"#,
            #"(?<!was )(?<!were )(?<!been )\bstill (?:\w+ )?"# + trouble + #"\b"#, #"\bstill needs? (?:work|\w+ing|to be)\b"#, #"\b(?:is|are) still open(?=\W*$)"#,
            #"\bstill ha(?:s|ve) (?:\w+ ){0,2}(?:wrong|bugs?|issues?|problems?|errors?|gaps?)\b"#,
            #"\b(?:is|are|stays?|looks?|comes? (?:out|up|back)) (?:just |completely |now |still )?(?:blank|empty|broken|cut off|garbled|garbage|flaky|unreliable|unstable|off by(?! default))\b"#,
            #"\b(?:isn't|aren't) (?:sent|saved|shown|applied)(?=\W*$)"#, #"\bdidn't get to\b"#, #"\bdoesn't (?:seem to )?have any effect\b"#, #"\bstill (?:\w+ ){1,3}(?:broken|wrong)\b"#,
            #"\bfails to (?:start|boot|come up|deploy|connect|load)\b"#, #"\bfailed to (?:start|boot|come up|deploy|connect|load) (?:in|on) (?:prod(?:uction)?|staging|main)\b"#,
            #"(?<!now )\breturns an? [45]\d\d\b(?! now\b)"#, #", except(?=\W*$)"#, #"\bthrows an? (?:\d+|error|exception)\b"#, #"\bnever (?:completes|finishes|returns|loads|arrives|shows up|starts)\b"#, #"\bdoes nothing\b"#,
            #"^(?:so )?(?:nothing (?:was |has )?changed|changed nothing)\W*$"#, #"\bhaven't changed anything\b"#,
        ]),
        (.waits, [
            #"\bi(?:'ll| will)? need (?:you|your|the|an?|access)\b"#, #"\b(?:you'll|you will) need to give\b"#,
            #"\bneeds your (?:ok|okay|approval|decision|login|access)\b"#, #"\bwaiting (?:on|for) (?:you|your)\b"#,
            #"\bi (?:have no|don't have(?: any| the)?) (?:\w+ )?(?:access|permissions?|credentials|key|fix)\b"#, #"\b(?:permission|access) denied\b"#,
            #"\b(?:rejected|rejects|refused|refuses) my\b"#, #"\brefuses? to\b(?!.*\bwithout\b)"#, #"\bpush rejected\b|\bremote rejected\b"#,
            #"\b(?:push|deploy(?:ment)?|merge|upload|release|request|commit) (?:was|got|is|were) (?:rejected|refused|denied|blocked)\b"#,
        ]),
        (.blocked, [
            #"\b(?:none|neither) of (?:them|these|those|it|the \w+)\b(?=.*(?:work|help|got|fix))"#, #"\bnothing (?:worked|helped|i (?:tried|did))\b"#,
            #"\b(?:this|that|it) (?:didn't|did not) (?:work|help)\b"#,
            #"\b(?:the|this) (?:deploy(?:ment)?|build|upgrade|migration|install(?:ation)?|import|update|push|merge|fix|request) (?:failed|timed out)\b"#,
            #"^unfortunately\b.*(?:n't|\bnot|\bunable|\bfailed|\bno)\b"#,
        ]),
        (.unsure, [
            #"(?:\b(?:i|we) ?(?:still |also )?|^)(?:"# + cant + #"|haven't|have not|didn't|did not) (?:\w+ )?(?:test(?:ed)?|check(?:ed)?|verif(?:y|ied)|confirm(?:ed)?|compiled?|reproduced?|(?:run|ran)(?! (?:it|the script|the migration)\b)|tried|try|validated?)\b(?!.*"# + elsewhere + ")",
            #"\b(?:haven't|hasn't|have not|has not) been (?:run|tested|verified|checked|tried)\b(?!.*"# + elsewhere + ")",
            #"\bi (?:don't know|can't explain)\b"#, #"\bi (?:don't|can't) (?:see|understand|say|promise|be sure|guarantee)(?=\W*$| (?:it|that|this|for)\b)"#,
            #"\bi'm not (?:\w+ )?(?:sure|certain)\b"#, #"\bi can't tell\b"#, #"\b(?:untested|unverified)\b(?!.*"# + elsewhere + ")",
        ]),
        (.done, [
            #"^(?:done|fixed|resolved|solved|shipped|deployed|published|released|pushed|merged|implemented|finished|completed?|all (?:set|done|good|green)|works)\b"#,
            #"\b(?:is|are|'s|'re|(?:has|have|'ve) been) (?:now |all |both )?(?:fixed|gone|resolved|solved|done|correct|handled|live|up|green|clean|in place|in(?=\W*$| and\b)|working|complete|finished|ready|deployed|implemented|running|published|released|pushed|merged)\b"#,
            #"\b(?:i|we)(?:'ve| have)? (?:just |now |also )?(?:fixed|finished|solved|resolved|implemented|shipped|deployed|completed|published|released|pushed|merged)\b"#,
            // "Backfill complete", "Draft is in the docs folder".
            #"^(?!(?:not|no|none|nothing|never|half)\b)(?:\w+ ){1,3}(?:complete|completed|finished|done|succeeded)(?=\W*$|:)"#, #"\b(?:draft|plan|post|page) is (?:in|at)\b"#,
            #"\bfixed (?:it|that|them|this|both|all)\b"#, #"\bworks\b"#, #"\bno longer\b"#, #"\beverything (?:builds|compiles|loads|runs)\b"#,
            #"\b(?:tests?|suite|build|checks?|ci|everything|it|all|now|both)(?: \w+)? pass(?:es|ed)?\b"#, #"\b[1-9][\d,]* passed\b"#,
        ]),
        (.worked, [
            #"^(?:(?:i|we)(?:'ve| have)? )?(?:also |just |then )?(?!need|indeed|speed|seed|feed|unused|tried|failed|stopped|reverted|crashed|refused|rejected|wanted|needed|looked|checked|reviewed|expected|timed|based)(?:\w+ed|wrote|rewrote|set up|built|made|put|cut|split|written|ran|sent)\b(?! (?:it|them|everything|all of it) back)"#,
            // "Migration applied in production in 48 s", "40 branches deleted", and not "it was changed on Tuesday".
            #"^(?!(?:not|no|none|nothing|never)\b)(?!.*\b(?:was|were|is|are|be|got|last)\b)(?:[\w,]+ ){1,3}(?:added|applied|changed|copied|created|deleted|deployed|imported|migrated|moved|processed|removed|renamed|sent|updated)(?=\W*$|: | (?:in|on|to|from|for)\b)"#,
            #"(?<!right )(?<!for )\bnow(?=\W*$|,)"#,
        ]),
    ])

    /// What it says of its turn, by its clauses' claims, and whether it
    /// ends by asking you something. When its claims don't agree, it's
    /// neither a give-up nor a win. This is a guess, made with patterns,
    /// and now and then a wrong one: what Boop shows for it stays small
    /// (`MomentRule.finish`), and a turn that asks is a question first.
    ///
    /// | It claims | It says |
    /// | --- | --- |
    /// | anything that isn't done, and it asks | a question: it's your turn, and nothing failed |
    /// | it couldn't | stuck; partly when it also got something working, did something first, or only can't vouch for it |
    /// | some of it isn't working | partly |
    /// | it waits for something of yours | done when it works all the same, else partly |
    /// | a try failed | done when it then works; partly when it did something; else stuck |
    /// | it can't vouch for it | done when it works all the same, else partly |
    /// | it works, or it did something and asks what's next | done |
    /// | it did something | other |
    /// | nothing | a question if it asks, else nothing: a plain finish, one that then offers more too |
    public static func claim(in text: String) -> (kind: Kind?, asks: Bool) {
        let said = sentences(text), asks = asks(said)
        let claimed = said.flatMap(clauses).compactMap(claim(of:))
        let has = { claimed.contains($0) }
        if asks, has(.stuck) || has(.partly) || !has(.done) && (has(.waits) || has(.blocked) || has(.unsure)) { return (.question, asks) }
        if let stuck = claimed.firstIndex(of: .stuck) {
            return (has(.done) || has(.unsure) || claimed[..<stuck].contains { $0 == .worked || $0 == .partly } ? .partly : .stuck, asks)
        }
        if has(.partly) { return (.partly, asks) }
        if has(.done) { return (.done, asks) }
        if has(.waits) { return (.partly, asks) }
        if has(.blocked) { return (has(.worked) ? .partly : .stuck, asks) }
        if has(.unsure) { return (.partly, asks) }
        if has(.worked) { return (asks ? .done : .other, asks) }
        return (asks && !(said.count > 1 && said.last.map(offer.matches) == true) ? .question : nil, asks)
    }

    /// What one clause claims. After a "but", trouble told plainly is enough.
    static func claim(of clause: String) -> Claim? {
        let turned = clause.lowercased().hasPrefix("but "), own = turned ? String(clause.dropFirst(4)) : clause
        let claim = claims.first(in: own)?.value
        return turned && claim != .stuck && caveat.matches(own) ? .partly : claim
    }

    private static let caveat = Pattern(#"\b(?:"# + trouble + #"|crash(?:es|ing)|fails|slow|worse|off by(?! default)|resets|can't (?:find|reach|load|open|see)|there's no (?!need|rush|hurry|harm|reason|difference))\b"#)

    /// Its last sentence is a question, or the one before it is, put to you
    /// ("Want me to open a PR? It's ready.").
    static func asks(_ said: [String]) -> Bool {
        guard let last = said.last else { return false }
        return question.matches(last) || (said.dropLast().last.map { question.matches($0) && toYou.matches($0) } ?? false)
    }

    static let question = Pattern(#"\?[\W_]*$"#), toYou = Pattern(#"\b(?:you|want me|should i|shall i)\b"#)
    /// A question that offers to do more, after telling what is done.
    static let offer = Pattern(#"^(?:(?:do you |would you )?(?:want|like) (?:me|it|them|that)\b|would you like\b|(?:should|shall) i (?:also|do the same|go (?:on|ahead)|continue|open|push|commit|merge|deploy|ship)\b)"#)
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
    static let aside = Pattern(#"\b(?:because|since|when(?:ever)?|once|as soon as|if|unless|until|while|before|after|who|(?<!, )which|where|(?<!, )though|even though|(?<!, )although|in case|so that|whether|why|how|what|(?:it|error|button|page|section|log|message|text) (?:now )?says?|(?<=\w )that(?! i (?:don't|can't|couldn't|haven't|still)\b))\b[^,;\n]*"#)
    static let ifs = Pattern(#"^(?:when(?:ever)?|if|unless|once|as soon as)\b"#)
    static let turning = Pattern(#", (?:and|so|which|though|although) |,? (?=but )"#)

    /// A sentence's own claims, one a clause, one it turns to with its "but"; the whole of one that's all aside, and none of an if.
    static func clauses(_ sentence: String) -> [String] {
        let own = aside.replaced(in: sentence)
        return own.contains(where: \.isLetter) ? turning.split(own) : ifs.matches(sentence) ? [] : turning.split(sentence)
    }
}

extension Reading where Of == MessageText {
    /// Whether it asks you something, a given label's question too.
    public var asksYou: Bool { asks || kind == .question }
}
