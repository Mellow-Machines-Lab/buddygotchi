import Foundation

/// The feelings brain as one table of named numbers, learned from the souls
/// and the mood files: `steering/feelings.json`, which
/// `internal/tools/net` writes (its README has the steps). It has no case
/// of its own for anything: a happening pushes the feelings, a push leaks
/// to the feelings near it, each feeling fades by its half-life, and each
/// choice is a row of weights. To steer it, change the words and train it
/// again, or change a number. An empty one feels nothing and does nothing
/// by itself.
public struct FeelingsNet: Sendable, Equatable {
    typealias Feeling = Feelings.Feeling
    typealias Push = [Feeling: Double]

    /// A choice's score: its bias, what each feeling and each fact of now
    /// (`Feelings.Moment`) add, and what a temperament does.
    struct Row: Sendable, Equatable {
        var bias = 0.0
        var feel: Push = [:]
        var at: [Feelings.Moment: Double] = [:]
        var lean: [Temperament: Double] = [:]

        func score(_ s: Feelings.State, _ x: [Feelings.Moment: Double], _ t: Temperament?) -> Double {
            bias + feel.reduce(0) { $0 + $1.value * s[$1.key] } + at.reduce(0) { $0 + $1.value * (x[$1.key] ?? 0) } + (t.flatMap { lean[$0] } ?? 0)
        }
    }

    /// What a temperament changes: how things push it, and how many times
    /// longer a feeling lasts.
    struct Style: Sendable, Equatable {
        var pushes: [Feelings.Happening: Push] = [:]
        var lasts: Push = [:]
    }

    /// How things stand, as the net reads it.
    enum Stand: String, CaseIterable, Sendable {
        case hourUntouched, evening, night, longDay, littleTime, dayApart

        /// 0 to 1, but for each hour untouched, 3 at most.
        func size(_ s: Feelings.Standing) -> Double {
            let hour = 3_600_000.0
            let isNight = s.minuteOfDay.map { $0 >= 22 * 60 || $0 < 5 * 60 } ?? false
            switch self {
            case .hourUntouched: return min(3, Double(s.untouchedMs ?? 0) / hour)
            case .evening: return isNight || (s.minuteOfDay ?? 0) >= 20 * 60 ? 1 : 0
            case .night: return isNight ? 1 : 0
            case .longDay: return min(1, max(0, Double(s.hereMs ?? 0) / hour - 4) / 4)
            case .littleTime:
                let content = Closeness.Stage.content.from
                return min(1, max(0, (content - (s.closeness ?? content)) / content * 1.5))
            case .dayApart: return (s.sinceTouchedMs ?? 0) >= Feelings.lonelyAfterMs ? 1 : 0
            }
        }
    }

    /// How readily Boop asks, moves and talks: 0 as it learned, 1 much
    /// more, -1 much less. A row like the learned ones, so it can lean at a
    /// moment, as calmer late at night. The owner's to set; training leaves
    /// it alone, and the limits hold whatever it is.
    var liveliness = Row()

    var pushes: [Feelings.Happening: Push] = [:]
    var near: [Feeling: Push] = [:]
    var minutes: Push = [:]
    var standing: [Stand: Push] = [:]
    var temperaments: [Temperament: Style] = [:]
    var faces: [String: Row] = [:]
    /// What the slot's likeliest face has over the rest.
    var firstFace = 0.0
    var asks: [String: Row] = [:]
    /// How far over asking nothing an ask is asked, not only offered.
    var askOver = Row()
    var whims: [String: Row] = [:]
    var notices: [String: Row] = [:]

    public init() {}

    // MARK: Feeling

    /// What Boop feels at `now`, after `tokens`, oldest first, as things stand.
    public func feel(_ tokens: [Feelings.Token], now: Int64, standing: Feelings.Standing = .init(),
                     temperament: Temperament? = nil) -> Feelings.State {
        var s = Feelings.State(), last: Int64?
        let style = temperament.flatMap { temperaments[$0] } ?? Style()
        for token in tokens.suffix(Feelings.mostTokens) where token.at <= now && now - token.at <= Feelings.windowMs {
            fade(&s, by: token.at - (last ?? token.at), style)
            let push = (pushes[token.what] ?? [:]).merging(style.pushes[token.what] ?? [:], uniquingKeysWith: +)
            add(leaked(push).mapValues { $0 * token.weight }, to: &s)
            last = token.at
        }
        fade(&s, by: now - (last ?? now), style)
        var push: Push = [:]
        for (stand, to) in self.standing {
            let size = stand.size(standing)
            push.merge(to.mapValues { $0 * size }, uniquingKeysWith: +)
        }
        add(leaked(push), to: &s)
        return s
    }

    /// The feelings leaning on the mood on the screen, `mood` at an
    /// upset's `level`: that feeling is at least as strong as its face
    /// says, and no other mood's feeling is as strong (under a calm face,
    /// none is more than half), so what Boop does goes with the face it
    /// shows. The feelings that aren't moods stay as they are.
    public func anchored(_ s: Feelings.State, mood: String, level: Int) -> Feelings.State {
        var out = s
        let shown = Feeling.moods.first { $0.name == mood }
        var top = 0.5
        if let f = shown {
            out[f] = max(s[f], 0.45 + 0.15 * Double(max(1, min(3, level))))
            top = out[f] - 0.1
        }
        for g in Feeling.moods where g != shown { out[g] = min(out[g], top) }
        // A feeling the screen shows leaks as a push does.
        if let f = shown { for (to, share) in near[f] ?? [:] { out[to] = max(out[to], out[f] * share) } }
        return out
    }

    /// `push`, with what each push up leaks to the feelings near it.
    private func leaked(_ push: Push) -> Push {
        push.reduce(into: push) { out, p in
            for (to, share) in near[p.key] ?? [:] where p.value > 0 { out[to, default: 0] += p.value * share }
        }
    }

    /// A push up goes through the room left, and one down through what is
    /// there: the tenth good thing moves it less than the first.
    private func add(_ push: Push, to s: inout Feelings.State) {
        for (f, x) in push { s[f] = x > 0 ? s[f] + (1 - s[f]) * (1 - exp(-x)) : s[f] * exp(x) }
    }

    private func fade(_ s: inout Feelings.State, by ms: Int64, _ style: Style) {
        guard ms > 0 else { return }
        for f in Feeling.allCases { s[f] *= pow(0.5, Double(ms) / 60_000 / ((minutes[f] ?? 30) * (style.lasts[f] ?? 1))) }
    }

    // MARK: Choosing

    /// What a full `liveliness` takes from doing nothing.
    static let lively = 0.5

    /// `rows`' scores, with doing nothing, the row `still`, worth less the livelier Boop is.
    private func scores(_ rows: [String: Row], still: String, _ s: Feelings.State, _ x: [Feelings.Moment: Double], _ t: Temperament?) -> [String: Double] {
        var out = rows.mapValues { $0.score(s, x, t) }
        out[still]? -= max(-1, min(1, liveliness.score(s, x, t))) * Self.lively
        return out
    }

    /// A face's weight in the pick among those that fit.
    func weight(_ face: String, first: Bool, _ s: Feelings.State, _ x: [Feelings.Moment: Double], _ t: Temperament?) -> Double {
        exp(((faces[face] ?? Row()).score(s, x, t) + (first ? firstFace : 0)) / Feelings.tossUp)
    }

    /// The ask among `offered` (`Actions.offered`, with none) for the
    /// feelings `s` at the moment `x`, and each one's share of the roll.
    public func ask(_ s: Feelings.State, at x: [Feelings.Moment: Double], among offered: [String], roll: UInt64,
                    temperament: Temperament? = nil) -> (choice: String, p: [String: Double])? {
        Feelings.pick(askScores(s, at: x, temperament: temperament), among: offered, roll: roll)
    }

    /// Every ask's score: what a replay shows beside the pick.
    public func askScores(_ s: Feelings.State, at x: [Feelings.Moment: Double], temperament: Temperament? = nil) -> [String: Double] {
        scores(asks, still: Actions.none, s, x, temperament)
    }

    /// The step for `ask`, the pick, for the feelings `s` at the moment
    /// `x`. Asking nothing is a show. How strong an ask must be is learned
    /// (`askOver`); how many, and how soon after the last, is not.
    public func askStep(_ s: Feelings.State, at x: [Feelings.Moment: Double], ask: String, temperament: Temperament? = nil) -> Feelings.Step {
        let all = askScores(s, at: x, temperament: temperament)
        guard ask != Actions.none, let score = all[ask] else { return .show }
        let over = score - (all[Actions.none] ?? 0)
        if x[.offeredLately] != nil { return .show }
        let asked = (x[.asksToday] ?? 0) * Double(InviteLedger.mostADay)
        return over >= askOver.score(s, x, temperament) && asked < Double(Feelings.asksADay) && x[.askedLately] == nil ? .ask : .offer
    }

    /// The whim among `offered` (`Whims`' ids, with none) for the feelings
    /// `s` at the moment `x`.
    public func whim(_ s: Feelings.State, at x: [Feelings.Moment: Double], among offered: [String], roll: UInt64,
                     temperament: Temperament? = nil) -> (choice: String, p: [String: Double])? {
        Feelings.pick(scores(whims, still: Actions.none, s, x, temperament), among: offered, roll: roll)
    }

    /// Whether Boop says its small talk or keeps it to itself
    /// (`NoticingRules.small`), for the feelings `s` at the moment `x`
    /// (`Feelings.moment(_:standing:at:)`), and each choice's share of the roll.
    public func speaks(_ s: Feelings.State, at x: [Feelings.Moment: Double], roll: UInt64,
                       temperament: Temperament? = nil) -> (say: Bool, p: [String: Double]) {
        let pick = Feelings.pick(scores(notices, still: NoticingRules.keep, s, x, temperament), among: [NoticingRules.say, NoticingRules.keep], roll: roll)
        return (pick?.choice == NoticingRules.say, pick?.p ?? [:])
    }

    /// Whether Boop says the small talk `n` it noticed at the event `seq`,
    /// for the feelings `s` at the moment `x`, and saying's share
    /// of the roll: rolled by the event and the noticing, so a replay
    /// answers the same (`NoticingRules.roll`). Nil for what isn't small talk.
    public func speaks(_ n: NoticingRules.Noticing, feels s: Feelings.State, at x: [Feelings.Moment: Double],
                       seq: Int, temperament: Temperament? = nil) -> (say: Bool, share: Double)? {
        guard let w = n.weigh else { return nil }
        let pick = speaks(s, at: x.merging(Feelings.moment(w)) { _, b in b }, roll: NoticingRules.roll(seq, n), temperament: temperament)
        return (pick.say, pick.p[NoticingRules.say] ?? 0)
    }
}

extension FeelingsNet: Decodable {
    /// The steering file's name, with no extension.
    static let file = "feelings.json"

    /// The net of a steering folder, or nil for one with none.
    public init?(steering folder: URL) throws {
        let file = folder.appendingPathComponent(Self.file)
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        self = try JSONDecoder().decode(Self.self, from: Data(contentsOf: file))
    }

    private enum Key: String, CodingKey {
        case liveliness, pushes, near, minutes, standing, temperaments, faces, firstFace, asks, askOver, whims, notices
    }

    /// Names as the file has them. One nobody knows is an error: a number
    /// that's never read would be steering that does nothing.
    static func named<K: Hashable, V>(_ raw: [String: V], _ key: (String) -> K?) throws -> [K: V] {
        try raw.reduce(into: [:]) { out, e in
            guard let k = key(e.key) else {
                throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "\(file): no \(K.self) named \(e.key)"))
            }
            out[k] = e.value
        }
    }

    static func feeling(_ name: String) -> Feeling? { Feeling.allCases.first { "\($0)" == name } }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        func pushes(_ raw: [String: [String: Double]]) throws -> [Feelings.Happening: Push] {
            try Self.named(raw, Feelings.Happening.init(rawValue:)).mapValues { try Self.named($0, Self.feeling) }
        }
        liveliness = try c.decode(Row.self, forKey: .liveliness)
        self.pushes = try pushes(c.decode([String: [String: Double]].self, forKey: .pushes))
        near = try Self.named(c.decode([String: [String: Double]].self, forKey: .near), Self.feeling).mapValues { try Self.named($0, Self.feeling) }
        minutes = try Self.named(c.decode([String: Double].self, forKey: .minutes), Self.feeling)
        standing = try Self.named(c.decode([String: [String: Double]].self, forKey: .standing), Stand.init(rawValue:))
            .mapValues { try Self.named($0, Self.feeling) }
        struct RawStyle: Decodable { var pushes: [String: [String: Double]]?; var lasts: [String: Double]? }
        temperaments = try Self.named(c.decode([String: RawStyle].self, forKey: .temperaments), Temperament.init(rawValue:)).mapValues {
            try Style(pushes: pushes($0.pushes ?? [:]), lasts: Self.named($0.lasts ?? [:], Self.feeling))
        }
        faces = try c.decode([String: Row].self, forKey: .faces)
        firstFace = try c.decode(Double.self, forKey: .firstFace)
        asks = try c.decode([String: Row].self, forKey: .asks)
        askOver = try c.decode(Row.self, forKey: .askOver)
        whims = try c.decode([String: Row].self, forKey: .whims)
        notices = try c.decode([String: Row].self, forKey: .notices)
    }
}

extension FeelingsNet.Row: Decodable {
    private enum Key: String, CodingKey { case bias, feel, at, lean }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        func part(_ key: Key) throws -> [String: Double] { try c.decodeIfPresent([String: Double].self, forKey: key) ?? [:] }
        bias = try c.decode(Double.self, forKey: .bias)
        feel = try FeelingsNet.named(part(.feel), FeelingsNet.feeling)
        at = try FeelingsNet.named(part(.at)) { name in Feelings.Moment.allCases.first { "\($0)" == name } }
        lean = try FeelingsNet.named(part(.lean), Temperament.init(rawValue:))
    }
}
