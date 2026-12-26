import Foundation

/// The mood map as rules: for each lasting mood, which cues move it, and to
/// which mood. This table is the one place the moves are written; how Boop
/// is and sounds in a mood is the pack's (`steering/moods/`), for the writer.
/// An event no row names leaves the mood where it is. How long a mood lasts and how strong it is
/// stay code's (`MoodOutput.fade`, `MoodOutput.level`). An upset, cross
/// or sad, has a strength, 1 to 3, and making up takes as much as the
/// upset: a row that makes up names how many steps its cue is worth
/// (`Move.eases`), the upset ends by it only from that strength or
/// under, and above it the cue takes those steps off (`eased`). `lonely` keeps its
/// guard (`MoodOutput.mayMiss`), since it's offered only while closeness is
/// low, and only closeness ends it (`Runtime.moodRules`).
/// `MoodMapTests` pins every row.
public enum MoodRules {
    /// What happened.
    public enum Cue: String, CaseIterable, Sendable {
        /// Kind words to Boop; praise or love; cheering it up.
        case kindWords = "kind words"
        /// Praise for the work, which is kind words too.
        case praise
        /// The person's own good news, or a wish for luck: it cheers Boop,
        /// but is no making up, so its own answer stays.
        case goodNews = "good news"
        /// The person saying sorry to Boop, or taking back what they said.
        case sorry
        /// The person thanking the agent.
        case thanks
        /// Rude words to Boop.
        case rudeWords = "rude words"
        /// The person sharing sad news.
        case sadNews = "sad news"
        /// Boop told to hush: it goes quiet, and its mood stays.
        case hush
        /// A stroke (or another soothing touch).
        case stroke
        /// Three or more pokes in a row, or shakes.
        case threePokes = "3+ pokes in a row"
        /// A check failing (while the agent works on).
        case checkFailed = "a failed check"
        /// A check failing again, right after it failed.
        case checkFailedAgain = "a check failing again"
        /// A check passing after it failed.
        case checkFixed = "a check passing after it failed"
        /// A check passing after it failed again and again (`MomentRule.hardFrom`).
        case checkFixedAtLast = "a check passing after failing again"
        /// A turn short of very long finishing failed.
        case turnFailed = "a failed turn short of very long"
        /// A very long turn failing.
        case veryLongFailed = "a very long turn failing"
        /// The agent giving up.
        case gaveUp = "the agent giving up"
        /// A long turn's hard work done.
        case longDone = "a long turn's hard work done"
        /// A very long turn finishing done.
        case veryLongDone = "a very long turn finishing done"
        /// Any turn finishing done.
        case turnDone = "a turn finishing done"
        /// A long turn working on.
        case longWorking = "a long turn working on"
        /// The person sounding frustrated.
        case frustrated = "the person sounding frustrated"
        /// You back from away.
        case back = "you back from away"
        /// A quiet moment, you back or an idle check-in, while closeness is low.
        case missesYou = "a quiet moment while closeness is low"

        /// What the writer may read your words as (`WriterAnswer.happening`).
        init?(_ words: Feelings.Happening) {
            switch words {
            case .kindWords: self = .kindWords
            case .praise: self = .praise
            case .thanks: self = .thanks
            case .sorry: self = .sorry
            case .rudeWords: self = .rudeWords
            case .sadNews: self = .sadNews
            case .frustrated: self = .frustrated
            default: return nil
            }
        }
    }

    /// One move: in `from`, `cue` moves the mood `to`. A move that makes
    /// up with an upset is worth `eases` steps of its strength: it ends
    /// the upset only at that strength or under, and takes the steps off
    /// above it. 0 for every other move, which holds at any strength, or at
    /// `upTo` and under where it has one.
    public struct Move: Equatable, Sendable {
        public var from: String, cue: Cue, to: String
        public var eases = 0, upTo: Int?
    }

    /// Every move, mood by mood. When
    /// several cues hold at once, the first move listed for the mood wins
    /// (`move(from:cues:)`), so the stronger reason comes first.
    public static let moves: [Move] = {
        func row(_ from: String, _ pairs: [(Cue, String)]) -> [Move] { pairs.map { Move(from: from, cue: $0.0, to: $0.1) } }
        // Making up: what each cue is worth, in steps of the upset's strength.
        func makeUp(_ from: String, _ pairs: [(Cue, Int)]) -> [Move] { pairs.map { Move(from: from, cue: $0.0, to: "calm", eases: $0.1) } }
        return row("calm", [
            (.missesYou, "lonely"),
            (.veryLongFailed, "sad"), (.gaveUp, "sad"), (.sadNews, "sad"), (.rudeWords, "sad"),
            (.checkFixedAtLast, "proud"),
            (.checkFixed, "happy"), (.kindWords, "happy"), (.goodNews, "happy"), (.longDone, "happy"), (.veryLongDone, "happy"), (.thanks, "happy"), (.back, "happy"),
            // One failed check is how work goes, and how a test written
            // first starts; two quick pokes are a habit, not an attack. Each
            // gets a face, and the mood holds. The next is one too many.
            (.checkFailedAgain, "cross"), (.turnFailed, "cross"), (.threePokes, "cross"),
            (.frustrated, "focused"), (.longWorking, "focused"),
        ])
        + row("happy", [
            (.veryLongFailed, "sad"), (.gaveUp, "sad"), (.sadNews, "sad"), (.rudeWords, "sad"),
            (.checkFixedAtLast, "proud"), (.longDone, "proud"), (.veryLongDone, "proud"),
            (.turnFailed, "cross"), (.checkFailedAgain, "cross"), (.threePokes, "cross"),
            (.frustrated, "focused"), (.longWorking, "focused"),
        ])
        + row("focused", [
            (.veryLongFailed, "sad"), (.gaveUp, "sad"), (.sadNews, "sad"), (.rudeWords, "sad"),
            (.checkFixed, "proud"), (.longDone, "proud"),
            (.veryLongDone, "happy"), (.kindWords, "happy"), (.goodNews, "happy"), (.thanks, "happy"),
            (.turnFailed, "cross"), (.threePokes, "cross"),
        ])
        + row("proud", [
            (.veryLongFailed, "sad"), (.gaveUp, "sad"), (.sadNews, "sad"), (.rudeWords, "sad"),
            (.turnFailed, "cross"), (.checkFailedAgain, "cross"), (.threePokes, "cross"),
            (.frustrated, "focused"),
        ])
        + makeUp("cross", [(.sorry, 2), (.thanks, 1), (.kindWords, 1), (.goodNews, 1), (.stroke, 1)])
        + row("cross", [
            (.gaveUp, "sad"), (.veryLongFailed, "sad"), (.sadNews, "sad"), (.rudeWords, "sad"),
        ])
        // A fix ends what failed checks alone made (`MoodOutput.checksMost`).
        + makeUp("cross", [(.checkFixed, 2), (.turnDone, 1)])
        + row("cross", [
            (.frustrated, "focused"),
        ])
        // A failed check makes an annoyed or grumpy Boop dig in; a very
        // cross one stays cross.
        + [Move(from: "cross", cue: .checkFailed, to: "focused", upTo: 2)]
        // An upset ends in calm, never straight in happy: happy needs a
        // new good thing. A big win eases a sad mood too, a step.
        + makeUp("sad", [(.sorry, 2), (.kindWords, 1), (.goodNews, 1), (.thanks, 1), (.stroke, 1), (.checkFixed, 1),
                          (.longDone, 1), (.veryLongDone, 1)])
        + row("sad", [
            (.threePokes, "cross"),
        ])
        + row("lonely", [
            (.veryLongFailed, "sad"), (.gaveUp, "sad"),
            (.kindWords, "happy"), (.goodNews, "happy"),
        ])
    }()

    /// Every mood `cues` may move `from` to, in the order the map lists
    /// them: the first a pass may offer wins (`lonely` is offered only when
    /// it may begin). `level` is an upset's strength now: a cue that makes
    /// up ends it only from the strength it's worth.
    public static func moves(from: String, cues: Set<Cue>, level: Int = 1) -> [String] {
        moves.filter { $0.from == from && cues.contains($0.cue) && ($0.eases == 0 || level <= $0.eases) && level <= $0.upTo ?? level }
            .map(\.to).reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
    }

    /// The moods that end an upset: where its making up goes.
    public static func madeUp(from: String) -> Set<String> { Set(moves.filter { $0.from == from && $0.eases > 0 }.map(\.to)) }

    /// What making up does to an upset too strong for it to end: the cue
    /// of `cues` worth the most that the mood `from` makes up by, and the
    /// strength it leaves, or nil when none of them makes up, or one of
    /// them ends it (`moves`).
    public static func eased(from: String, cues: Set<Cue>, level: Int) -> (cue: Cue, to: Int)? {
        let made = moves.filter { $0.from == from && $0.eases > 0 && cues.contains($0.cue) }
        guard let most = made.max(by: { $0.eases < $1.eases }), level > most.eases else { return nil }
        return (most.cue, level - most.eases)
    }

    /// The cues that are your own doing toward Boop: its making up gets an
    /// answer (`MomentOutput`), where work's and time's are silent.
    public static let yours: Set<Cue> = [.sorry, .kindWords, .stroke]
}
