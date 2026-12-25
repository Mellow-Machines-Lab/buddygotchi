import Foundation

/// Your prompt's reading: what kind of work it asks for, how you sound,
/// how long it is and whose names it says.
public typealias PromptReading = Reading<PromptText>

/// Your prompt, as a reading reads it.
public enum PromptText: ReadingText {
    public enum Kind: String, CaseIterable, Sendable {
        case fix, feature, cleanup, refactor, tests, deploy, docs, question, other
        case carryOn = "carry_on"

        /// What you asked for, after `You asked claude on "api"`.
        public var words: String {
            switch self {
            case .fix: "for a fix"
            case .feature: "for something new"
            case .cleanup: "to clean up"
            case .refactor: "for a refactor"
            case .tests: "about tests"
            case .deploy: "to ship it"
            case .docs: "for docs"
            case .question: "a question"
            case .carryOn: "to carry on"
            case .other: "for something else"
            }
        }
    }

    public enum Tone: String, CaseIterable, Sendable {
        case calm, frustrated, rushed, polite, playful, shouting, careful

        /// How you sound, in the line; nil for calm, which says nothing.
        public var words: String? {
            switch self {
            case .calm: nil
            case .frustrated: "frustrated"
            case .rushed: "in a hurry"
            case .polite: "politely"
            case .playful: "playfully"
            case .shouting: "SHOUTING"
            case .careful: "carefully"
            }
        }
    }

    public static let calm = Tone.calm
    public static let shouting: Tone? = .shouting

    /// The tones a prompt's own words show, first match first; capitals are
    /// shouting. Frustration comes first, as a fed-up "please" or "thanks"
    /// is no nicety, and is what's said of the work or to the agent ("this
    /// is wrong", "you broke", "again??"), never a word a feature could be
    /// about ("the wrong password page"). A strong swear is heard and
    /// quoted nowhere: it matches no words of its own.
    public static let toneCues = Cues<Tone>([
        (.frustrated, [
            // It still doesn't work.
            #"\bstill (?:not|broken|wrong|the same|fail(?:s|ing)?|crash(?:es|ing)?|happen(?:s|ing))\b"#,
            #"\bstill (?:does|do|is|wo) ?n[o']?t\b"#,
            #"\b(?:broken|broke|wrong|fail(?:s|ing|ed)?|crash(?:es|ing|ed)?|red) again\b"#, #"\bagain ?(?:\?|!!)"#, #"\b(?-i:AGAIN)\b"#,
            #"(?:^|[,.!] ?)(?:still )?(?:the )?same (?:error|problem|issue|bug|result)\b"#, #"\bkeeps? (?:breaking|failing|crashing)\b"#,
            #"\bwhy (?:does|do) (?:this|it|that) keep\b"#, #"\bwhy (?:is|are|does|do) (?:this|it|that|the \w+) still\b"#,
            #"\bdid ?n[o']?t (?:fix|change|do) anything\b"#,
            // It's bad.
            #"\b(?:that|this|it)(?:'s|s| is) (?:(?:just|so|all|really|completely|totally) )*(?:wrong|garbage|ridiculous|useless|terrible|awful|nonsense|crap|worse|a mess|a joke|annoying)\b"#,
            #"\b(?:completely|totally|utterly) (?:wrong|broken|useless)\b"#, #"\bmakes no sense\b"#,
            // I said so already.
            #"\bnot what i (?:asked|wanted|meant|said)\b"#, #"\bi (?:didn't|never) ask\b"#, #"\btold you\b"#, #"^(?:no\W+)?i said\b"#,
            #"\bi(?:'ve)? (?:already|just) (?:told|said|asked)\b"#, #"\bhow many times\b"#, #"\b(?:properly|right) this time\b"#,
            #"\b(?:this is|for) the (?:second|third|fourth|fifth|\d+th|last) time\b"#,
            // You did that.
            #"\byou (?:just |completely |totally )?(?:broke|wiped|ruined|messed|screwed|ignored|destroyed|killed)\b"#,
            #"\bwhy (?:did|would) you (?:even|delete|wipe|break|touch|ignore|undo)\b"#, #"\bwhy (?:do|are) you (?:keep|always|still)\b"#,
            #"\bdid you even\b"#, #"\bfor (?:breaking|deleting|ruining|wiping|ignoring|nothing)\b"#, #"\bin circles\b"#,
            #"^stop[.!,]"#, #"\bstop (?:touching|changing|rewriting|deleting|guessing|ignoring|breaking|apologizing)\b"#,
            // Enough.
            #"^(?:oh )?(?:great|nice|perfect|wonderful|cool)\W+now (?:nothing|it|the \w+)\b"#, #"^(?:oh )?(?:seriously|really) ?\?"#,
            #"\b(?:are you|you're|you must be) (?:kidding|joking|serious)\b"#, #"\bundo everything\b"#, #"\brevert (?:it all|everything)\b"#,
            #"\bi give up\b"#, #"\b(?:tired|sick) of\b"#, #"\bfed up\b"#, #"\bfrustrat(?:ed|ing)\b"#,
            #"\b(?:wtf|ffs|u+gh+|a+r+gh+|nope|dammit|damn it|come on)\b"#, #"\bwhat the (?:hell|heck)\b"#, #"\bfor (?:god|christ|pete)'?s'? sake\b"#,
            #"(?=\b(?:fuck\w*|(?<!holy )shit|bullshit)\b(?! (?:good|great|awesome|amazing|yes|yeah)))"#,
        ]),
        (.careful, [#"\b(?:ultrathink|think hard|careful|double-check|check with me)\b"#]),
        (.rushed, [#"\b(?:asap|quickly|hurry|urgent(?:ly)?|emergency)\b"#,
                   // In a question it only means "at present".
                   #"(?<!(?:^|[.!?\n] ?)(?:what|how|which|who|is|are)\b[^.!?\n]{0,80})\bright now\b(?!')(?![^.!?\n]*\?)"#,
                   // Something people use is down, never "is down to two".
                   #"\b(?:is|are|went) down(?! (?:to|by|from|below|the))\b"#]),
        (.playful, [#"\b(?:lol|haha\w*|lmao)\b"#, "[😂🙃😅🤣]"]),
        (.polite, [#"\b(?:please|thank you(?! (?:page|note|email|screen|message|card))|thanks|sorry|appreciate)\b"#]),
    ])

    /// Without what only tells the words of a thing ("the button says
    /// please wait") or its case ("when the socket is still broken").
    public static func voiced(_ speech: String) -> String { aside.replaced(in: told.replaced(in: speech)) }

    static let told = Pattern(#"(?<!\bi )(?<!\bi just )\b(?:say|says|saying|said|reads|called|named|titled|label(?:l?ed)?|word|phrase|text|button) [^,.;!?\n]*"#)
    static let aside = Pattern(#"\b(?:when(?:ever)?|if|unless|after|while|who|which|about)\b[^,.;!?\n]*"#)
}
