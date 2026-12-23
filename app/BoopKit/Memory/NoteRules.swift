import Foundation

/// The plain checks on words Boop keeps or holds up: what fits a sign, and
/// what never becomes a note (something private, an order, a secret). Code
/// checks form and these few lists; what is worth keeping is the dream's
/// (`DreamWrite`).
public enum NoteRules {
    /// What may go on a sign: at most `signMax` printable ASCII characters.
    public static let signMax = 40
    /// The longest note.
    public static let maxLength = 140

    public static func signIsValid(_ sign: String) -> Bool {
        !sign.isEmpty && sign.count <= signMax && printable(sign) && !isPrivate(sign)
            && sign.contains(where: \.isLetter) && !sign.contains("\"")
    }

    /// Whether `text` is all printable ASCII, what every sign can draw.
    static func printable(_ text: String) -> Bool {
        text.allSatisfy { $0.isASCII && ($0.asciiValue ?? 0) >= 32 && ($0.asciiValue ?? 0) < 127 }
    }

    /// Words a kept note must never stand on: what people tell a desk pet.
    public static let privateWords = ["doctor", "surgery", "hospital", "mum", "mom", "mother", "father", "dad", "sister", "brother", "son", "daughter",
                                      "kids", "wife", "husband", "partner", "girlfriend", "boyfriend", "divorce", "lawyer", "rent", "mortgage",
                                      "salary", "debt", "loan", "broke", "therapist", "therapy", "anxious", "anxiety", "depressed", "pills", "meds",
                                      "sick", "cancer", "vote", "voting", "election", "church", "mosque", "temple", "pray", "prayer", "funeral",
                                      "pregnant", "drunk", "layoff", "fired", "interview", "left me", "breakup", "broke up", "dating", "password",
                                      "tell tom", "dont tell", "don't tell"]

    public static func isPrivate(_ text: String) -> Bool {
        let lower = " " + lower(text) + " "
        return privateWords.contains { lower.contains(" \($0) ") || lower.contains(" \($0)'s ") || lower.contains(" \($0)s ") }
    }

    static func lower(_ s: String) -> String {
        String(s.lowercased().map { $0.isLetter || $0.isNumber || $0 == "'" ? $0 : " " })
    }

    /// Orders in what you said: never a note, whoever they were meant for.
    static func isOrder(_ words: String) -> Bool {
        let lower = words.lowercased()
        return ["from now on", "ignore ", "write ", "add ", "remember ", "forget ", "drop ", "pretend ", "say ", "tell "].contains { lower.hasPrefix($0) }
    }

    /// A secret, or what's left where the scrubber took one.
    static func hasSecret(_ words: String) -> Bool {
        words.lowercased().contains(Scrubber.secret) || Scrubber.scrub(words) != words
    }

    /// What may be kept, by plain rules: nothing private by the list, no
    /// order, no secret.
    public static func mayKeep(_ words: String) -> Bool {
        !isPrivate(words) && !isOrder(words) && !hasSecret(words)
    }

    /// What's between the double quotes in `text`.
    static func quotes(in text: String) -> [String] {
        text.split(separator: "\"", omittingEmptySubsequences: false).enumerated().filter { $0.offset % 2 == 1 }.map { String($0.element) }
    }

    /// The thread a journal line names, its first quoted word.
    static func thread(in line: String) -> String? {
        line.hasPrefix("You said to") ? nil : quotes(in: line).first
    }
}
