import Foundation

/// The feelings brain as one table of named numbers, learned from the souls
/// and the mood files: `steering/feelings.json`, which
/// `internal/tools/net` writes (its README has the steps). It has no case
/// of its own for anything: a happening pushes the feelings, a push leaks
/// to the feelings near it, each feeling fades by its half-life, and each
/// choice is a row of weights. To steer it, change the words and train it
/// again, or change a number.
///
/// It answers what `Feelings`' own tables answer, by the same names. Only
/// one of the two is asked: the one Boop runs on (`PageBuilder.net`).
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

    var pushes: [Feelings.Happening: Push]
    var near: [Feeling: Push]
    var minutes: Push
    var standing: [Stand: Push]
    var temperaments: [Temperament: Style]
    var faces: [String: Row]
    /// What the slot's likeliest face has over the rest.
    var firstFace: Double
    var asks: [String: Row]
    /// How far over asking nothing an ask is asked, not only offered.
    var askOver: Row
    var whims: [String: Row]
    var notices: [String: Row]

    // MARK: Feeling

    func feel(_ tokens: [Feelings.Token], now: Int64, standing: Feelings.Standing, temperament: Temperament?) -> Feelings.State {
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

    /// A face's weight in the pick among those that fit.
    func weight(_ face: String, first: Bool, _ s: Feelings.State, _ x: [Feelings.Moment: Double], _ t: Temperament?) -> Double {
        exp(((faces[face] ?? Row()).score(s, x, t) + (first ? firstFace : 0)) / Feelings.tossUp)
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
        case pushes, near, minutes, standing, temperaments, faces, firstFace, asks, askOver, whims, notices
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
