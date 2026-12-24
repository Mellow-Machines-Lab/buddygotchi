import Foundation

/// The world server's wire format (internal/world/fixtures/), as the Mac
/// sends and reads it. The fixtures pin it: the server's tests check them,
/// and the Mac's decode them.
public enum World {
    /// The six things a buddy can be doing, as the world sees it.
    public enum Activity: String, Codable, Sendable, CaseIterable {
        case coding, testing, shipping, waiting, idle, asleep

        /// How a person says it: "coding", "waiting on its person".
        public var words: String {
            switch self {
            case .waiting: "waiting on its person"
            default: rawValue
            }
        }
    }

    /// A gesture one buddy sends another.
    public enum GestureKind: String, Codable, Sendable, CaseIterable {
        case boop, wave, heart, cheer
    }

    /// Where on Earth a buddy is, from its UTC offset: the server's
    /// `regions.ts`, whose boundaries this repeats for "you" on the band.
    public enum Region: String, Codable, Sendable, CaseIterable {
        case americas, europeAfrica = "europe_africa", asiaOceania = "asia_oceania"

        /// The World tab's name for it.
        public var name: String {
            switch self {
            case .americas: "Americas"
            case .europeAfrica: "Europe and Africa"
            case .asiaOceania: "Asia and Oceania"
            }
        }

        /// Where someone is, in a sentence: "in the Americas".
        public var within: String {
            switch self {
            case .americas: "in the Americas"
            case .europeAfrica: "in Europe or Africa"
            case .asiaOceania: "in Asia or Oceania"
            }
        }

        /// The region of a UTC offset in minutes, as the server works it out.
        public init?(offset: Int?) {
            guard let offset else { return nil }
            switch offset {
            case -720 ... -120: self = .americas
            case -105 ... 180: self = .europeAfrica
            case 195 ... 840: self = .asiaOceania
            default: return nil
            }
        }
    }

    /// The counts a buddy adds since its last send.
    public struct Counts: Codable, Equatable, Sendable {
        public var turns = 0, testsPassed = 0, ships = 0, linesChanged = 0

        public init(turns: Int = 0, testsPassed: Int = 0, ships: Int = 0, linesChanged: Int = 0) {
            self.turns = turns
            self.testsPassed = testsPassed
            self.ships = ships
            self.linesChanged = linesChanged
        }

        public var isEmpty: Bool { self == Counts() }

        public static func + (a: Counts, b: Counts) -> Counts {
            Counts(turns: a.turns + b.turns, testsPassed: a.testsPassed + b.testsPassed, ships: a.ships + b.ships,
                   linesChanged: a.linesChanged + b.linesChanged)
        }

        /// What's left of `a` once `b` is sent, never under 0: `b` may be a
        /// send kept over a quit, which counted what this launch never had.
        public static func - (a: Counts, b: Counts) -> Counts {
            Counts(turns: max(0, a.turns - b.turns), testsPassed: max(0, a.testsPassed - b.testsPassed),
                   ships: max(0, a.ships - b.ships), linesChanged: max(0, a.linesChanged - b.linesChanged))
        }

        enum CodingKeys: String, CodingKey {
            case turns, testsPassed = "tests_passed", ships, linesChanged = "lines_changed"
        }
    }

    /// What a buddy sends (`PUT /v1/buddies/me`): this, and nothing else,
    /// leaves the Mac. A test fails if a key is added.
    public struct State: Codable, Equatable, Sendable {
        public var seq: Int
        public var name: String
        public var level: Int
        public var utcOffset: Int
        public var activity: Activity
        public var day: String
        public var xpToday: Int
        public var added: Counts
        /// The days in a row with a full ring, and the buddy's colour, 0 to 7:
        /// what its card shows others.
        public var daysInARow: Int = 0
        public var color: Int = 0

        enum CodingKeys: String, CodingKey {
            case seq, name, level, utcOffset = "utc_offset", activity, day, xpToday = "xp_today", added
            case daysInARow = "days_in_a_row", color
        }
    }

    /// A gesture waiting for this buddy.
    public struct Gesture: Codable, Equatable, Sendable {
        public var kind: GestureKind
        public var fromRegion: Region?
        public var at: String
        /// Who sent it, as the world shows them: so it can be answered.
        public var from: Sender?

        public struct Sender: Codable, Equatable, Sendable {
            public var id: String
            public var name: String
            public init(id: String, name: String) { (self.id, self.name) = (id, name) }
        }

        public init(kind: GestureKind, fromRegion: Region?, at: String, from: Sender? = nil) {
            self.kind = kind
            self.fromRegion = fromRegion
            self.at = at
            self.from = from
        }

        enum CodingKeys: String, CodingKey { case kind, fromRegion = "from_region", at, from }

        /// A region this Mac doesn't know yet is no region.
        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            kind = try c.decode(GestureKind.self, forKey: .kind)
            fromRegion = try? c.decodeIfPresent(Region.self, forKey: .fromRegion)
            at = try c.decode(String.self, forKey: .at)
            from = try? c.decodeIfPresent(Sender.self, forKey: .from)
        }
    }

    /// The reply to a send: how the name shows, and the gestures waiting.
    public struct Reply: Decodable, Sendable {
        public var name: String?
        public var nameHidden: Bool?
        public var gestures: [Gesture]?
        /// The seq was counted before: the server kept that send's body, not this one's.
        public var duplicate: Bool?
        /// The buddy's place last week, or none.
        public var lastWeek: Place?
        /// The buddy's own medals.
        public var medals: Profile.Medals?
        /// Where you seem to be, for the weather until you type a city
        /// (`AppSettings.weatherGuess`): the server reads it from the
        /// address it answers, and keeps none of it.
        public var near: Near?

        public struct Near: Decodable, Equatable, Sendable {
            public var city: String
            public var latitude: Double
            public var longitude: Double

            var place: WeatherSource.Place { .init(city: city, latitude: latitude, longitude: longitude) }
        }

        enum CodingKeys: String, CodingKey {
            case name, nameHidden = "name_hidden", gestures, duplicate, lastWeek = "last_week", medals, near
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            name = try c.decodeIfPresent(String.self, forKey: .name)
            nameHidden = try c.decodeIfPresent(Bool.self, forKey: .nameHidden)
            gestures = try c.lenient(Gesture.self, forKey: .gestures)
            duplicate = try c.decodeIfPresent(Bool.self, forKey: .duplicate)
            lastWeek = try? c.decodeIfPresent(Place.self, forKey: .lastWeek)
            medals = try? c.decodeIfPresent(Profile.Medals.self, forKey: .medals)
            near = try? c.decodeIfPresent(Near.self, forKey: .near)
        }
    }

    /// The reply to joining: the buddy's id and its key, shown only here.
    public struct Joined: Decodable, Sendable {
        public var id: String
        public var key: String
        public var name: String
    }

    /// The week's league (`GET /v1/league`): the top rows by the week's
    /// XP, and with this buddy's key, its own place and last week's.
    public struct League: Decodable, Equatable, Sendable {
        public var week: String
        public var endsAt: String
        public var total: Int
        public var awake: Int
        public var withXP: Int
        public var rows: [Row]
        public var me: Me?
        public var lastWeek: Place?
        /// The Today board; nil from a server that has none yet.
        public var today: Today?
        /// Every row on either board, today's first; one on both is there twice.
        public var everyone: [Row] { (today?.rows ?? []) + rows }

        /// A buddy's row on a board: its XP is the week's on the league
        /// (`xp_week`), and its own day's on the Today board (`xp_today`).
        public struct Row: Decodable, Equatable, Sendable, Identifiable {
            public var place: Int
            public var id: String
            public var name: String
            public var level: Int
            public var color: Int
            public var activity: Activity
            public var xp: Int
            /// Its clock's, in minutes, for its place on the globe; nil from
            /// a server that doesn't say yet.
            public var utcOffset: Int?
            enum CodingKeys: String, CodingKey {
                case place, id, name, level, color, activity, xpWeek = "xp_week", xpToday = "xp_today", utcOffset = "utc_offset"
            }
            public init(place: Int, id: String, name: String, level: Int, color: Int, activity: Activity, xp: Int, utcOffset: Int? = nil) {
                (self.place, self.id, self.name, self.level, self.color, self.activity, self.xp, self.utcOffset) =
                    (place, id, name, level, color, activity, xp, utcOffset)
            }
            public init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                place = try c.decode(Int.self, forKey: .place)
                id = try c.decode(String.self, forKey: .id)
                name = try c.decode(String.self, forKey: .name)
                level = try c.decode(Int.self, forKey: .level)
                color = try c.decode(Int.self, forKey: .color)
                activity = try c.decode(Activity.self, forKey: .activity)
                xp = try c.decodeIfPresent(Int.self, forKey: .xpWeek) ?? c.decode(Int.self, forKey: .xpToday)
                utcOffset = try? c.decodeIfPresent(Int.self, forKey: .utcOffset)
            }
        }
        /// Your own place on a board, with the buddy just ahead and behind.
        public struct Me: Decodable, Equatable, Sendable {
            public var place: Int
            public var xp: Int
            public var topPercent: Int?
            public var ahead: Other?
            public var behind: Other?
            enum CodingKeys: String, CodingKey { case place, xpWeek = "xp_week", xpToday = "xp_today", topPercent = "top_percent", ahead, behind }
            public init(place: Int, xp: Int, topPercent: Int? = nil, ahead: Other?, behind: Other?) {
                (self.place, self.xp, self.topPercent, self.ahead, self.behind) = (place, xp, topPercent, ahead, behind)
            }
            public init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                place = try c.decode(Int.self, forKey: .place)
                xp = try c.decodeIfPresent(Int.self, forKey: .xpWeek) ?? c.decode(Int.self, forKey: .xpToday)
                topPercent = try c.decodeIfPresent(Int.self, forKey: .topPercent)
                ahead = try c.decodeIfPresent(Other.self, forKey: .ahead)
                behind = try c.decodeIfPresent(Other.self, forKey: .behind)
            }
        }
        /// The Today board: each buddy's XP on its own day, which starts at
        /// 5:00 where it lives, and the crown, the first of the last day
        /// that has ended everywhere.
        public struct Today: Decodable, Equatable, Sendable {
            public var withXP: Int
            public var rows: [Row]
            public var crown: Crown?
            public var me: Me?
            enum CodingKeys: String, CodingKey { case withXP = "with_xp", rows, crown, me }
            public init(withXP: Int, rows: [Row], crown: Crown? = nil, me: Me? = nil) {
                (self.withXP, self.rows, self.crown, self.me) = (withXP, rows, crown, me)
            }
            public init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                withXP = try c.decodeIfPresent(Int.self, forKey: .withXP) ?? 0
                rows = try c.lenient(Row.self, forKey: .rows) ?? []
                crown = try? c.decodeIfPresent(Crown.self, forKey: .crown)
                me = try? c.decodeIfPresent(Me.self, forKey: .me)
            }
        }
        /// A day's first buddy.
        public struct Crown: Codable, Equatable, Sendable {
            public var day: String
            public var id: String
            public var name: String
            public var xp: Int
            public init(day: String, id: String, name: String, xp: Int) { (self.day, self.id, self.name, self.xp) = (day, id, name, xp) }
        }
        /// The buddy just ahead or behind, and by how much XP.
        public struct Other: Codable, Equatable, Sendable {
            public var id: String
            public var name: String
            public var by: Int
            public init(id: String, name: String, by: Int) { (self.id, self.name, self.by) = (id, name, by) }
        }

        enum CodingKeys: String, CodingKey {
            case week, endsAt = "ends_at", total, awake, withXP = "with_xp", rows, me, lastWeek = "last_week", today
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            week = try c.decode(String.self, forKey: .week)
            endsAt = try c.decode(String.self, forKey: .endsAt)
            total = try c.decode(Int.self, forKey: .total)
            awake = try c.decode(Int.self, forKey: .awake)
            withXP = try c.decodeIfPresent(Int.self, forKey: .withXP) ?? 0
            rows = try c.lenient(Row.self, forKey: .rows) ?? []
            me = try c.decodeIfPresent(Me.self, forKey: .me)
            lastWeek = try c.decodeIfPresent(Place.self, forKey: .lastWeek)
            today = try? c.decodeIfPresent(Today.self, forKey: .today)
        }

        public init(week: String, endsAt: String, total: Int, awake: Int, withXP: Int, rows: [Row], me: Me? = nil, lastWeek: Place? = nil,
                    today: Today? = nil) {
            (self.week, self.endsAt, self.total, self.awake, self.withXP, self.rows, self.me, self.lastWeek, self.today) =
                (week, endsAt, total, awake, withXP, rows, me, lastWeek, today)
        }

        /// When the week ends, as a date.
        public var ends: Date? { World.iso.date(from: endsAt) }
    }

    /// A buddy's place in a closed week: its Monday, the place, the XP and how many had a place.
    public struct Place: Codable, Equatable, Sendable {
        public var week: String
        public var place: Int
        public var xp: Int
        public var of: Int
        public init(week: String, place: Int, xp: Int, of: Int) { (self.week, self.place, self.xp, self.of) = (week, place, xp, of) }
    }

    /// One buddy's public profile (`GET /v1/buddies/:id`).
    public struct Profile: Decodable, Equatable, Sendable, Identifiable {
        public var id: String
        public var name: String
        public var level: Int
        public var color: Int
        public var region: Region?
        public var utcOffset: Int?
        public var activity: Activity
        public var daysInARow: Int
        public var medals: Medals
        public var week: Week
        public var bestWeek: Int
        public var today: Today
        public var between: Between?

        public struct Medals: Codable, Equatable, Sendable {
            public var gold, silver, bronze: Int
            public init(gold: Int = 0, silver: Int = 0, bronze: Int = 0) { (self.gold, self.silver, self.bronze) = (gold, silver, bronze) }
            public var any: Bool { gold + silver + bronze > 0 }
        }
        public struct Week: Codable, Equatable, Sendable {
            public var xp: Int
            public var place: Int
            public init(xp: Int, place: Int) { (self.xp, self.place) = (xp, place) }
        }
        public struct Today: Codable, Equatable, Sendable {
            public var turns, ships, testsPassed: Int
            /// Its XP on its own day and its place on the Today board; nil
            /// from a server that has none yet.
            public var xp, place: Int?
            enum CodingKeys: String, CodingKey { case turns, ships, testsPassed = "tests_passed", xp, place }
            public init(turns: Int, ships: Int, testsPassed: Int, xp: Int? = nil, place: Int? = nil) {
                (self.turns, self.ships, self.testsPassed, self.xp, self.place) = (turns, ships, testsPassed, xp, place)
            }
        }
        /// What's between this buddy and the one asking.
        public struct Between: Codable, Equatable, Sendable {
            public var fromThem: Sent?
            public var fromYou: Sent?
            public var youBeatThem: String?
            enum CodingKeys: String, CodingKey { case fromThem = "from_them", fromYou = "from_you", youBeatThem = "you_beat_them" }
            public init(fromThem: Sent?, fromYou: Sent?, youBeatThem: String?) {
                (self.fromThem, self.fromYou, self.youBeatThem) = (fromThem, fromYou, youBeatThem)
            }
        }
        public struct Sent: Codable, Equatable, Sendable {
            public var kind: String
            public var at: String
            public init(kind: String, at: String) { (self.kind, self.at) = (kind, at) }
        }

        enum CodingKeys: String, CodingKey {
            case id, name, level, color, region, utcOffset = "utc_offset", activity, daysInARow = "days_in_a_row", medals, week,
                 bestWeek = "best_week", today, between
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decode(String.self, forKey: .id)
            name = try c.decode(String.self, forKey: .name)
            level = try c.decode(Int.self, forKey: .level)
            color = try c.decodeIfPresent(Int.self, forKey: .color) ?? 0
            region = try? c.decodeIfPresent(Region.self, forKey: .region)
            utcOffset = try c.decodeIfPresent(Int.self, forKey: .utcOffset)
            activity = (try? c.decode(Activity.self, forKey: .activity)) ?? .idle
            daysInARow = try c.decodeIfPresent(Int.self, forKey: .daysInARow) ?? 0
            medals = try c.decodeIfPresent(Medals.self, forKey: .medals) ?? Medals()
            week = try c.decode(Week.self, forKey: .week)
            bestWeek = try c.decodeIfPresent(Int.self, forKey: .bestWeek) ?? 0
            today = try c.decode(Today.self, forKey: .today)
            between = try c.decodeIfPresent(Between.self, forKey: .between)
        }

        public init(id: String, name: String, level: Int, color: Int = 0, region: Region?, utcOffset: Int?, activity: Activity,
                    daysInARow: Int, medals: Medals, week: Week, bestWeek: Int, today: Today, between: Between? = nil) {
            (self.id, self.name, self.level, self.color, self.region, self.utcOffset, self.activity) = (id, name, level, color, region, utcOffset, activity)
            (self.daysInARow, self.medals, self.week, self.bestWeek, self.today, self.between) = (daysInARow, medals, week, bestWeek, today, between)
        }
    }
}

extension World {
    /// The `world` event's kind for last week's league place, told once.
    public static let leagueKind = "league"

    /// A medal's mark for a place: `gold`, `silver`, `bronze`, else nil.
    public static func medal(_ place: Int) -> Moment.Mark? {
        place >= 1 && place <= 3 ? [.gold, .silver, .bronze][place - 1] : nil
    }

    /// "1st", "2nd", "23rd".
    public static func ordinal(_ n: Int) -> String { "\(n)\(ordinalSuffix(n))" }

    /// "st", "nd", "rd" or "th", for `n`.
    public static func ordinalSuffix(_ n: Int) -> String {
        let tens = n % 100, ones = n % 10
        return (11...13).contains(tens) ? "th" : ones == 1 ? "st" : ones == 2 ? "nd" : ones == 3 ? "rd" : "th"
    }

    /// The world's times, made once: a formatter is slow to make, and the
    /// popover's views read them on every render. It's thread-safe.
    nonisolated(unsafe) public static let iso = ISO8601DateFormatter()

    /// What Boop holds low in gold for last week: "2nd, 512 XP last week".
    public static func leagueSign(place: Int, xp: Int) -> String { "\(ordinal(place)), \(xp) XP last week" }

    /// What other buddies did, as a sentence: "Someone in Europe or
    /// Africa booped Mochi.", "3 buddies cheered your ship." `counts` is how
    /// many of each kind, `region` the one buddy's, and `held` says they
    /// waited while you were away or for the morning: "While you were
    /// away, 3 buddies booped Mochi and 2 cheered your ship."
    public static func sentence(_ counts: [(GestureKind, Int)], from region: Region?, by sender: String? = nil, held: Bool, name: String) -> String {
        let parts = counts.enumerated().map { i, c -> String in
            let (kind, count) = c
            let who = i > 0 ? (count > 1 ? "\(count)" : "one") : count > 1 ? "\(count) buddies"
                : sender ?? "someone" + (region.map { " " + $0.within } ?? "")
            let did = switch kind {
            case .boop: "booped \(name)"
            case .wave: "waved at \(name)"
            case .heart: count > 1 ? "sent \(name) hearts" : "sent \(name) a heart"
            case .cheer: "cheered your ship"
            }
            return "\(who) \(did)"
        }
        let s = (parts.count > 1 ? parts.dropLast().joined(separator: ", ") + " and " + parts.last! : parts.first ?? "") + "."
        return held ? "While you were away, " + s : (sender != nil ? s : s.prefix(1).uppercased() + s.dropFirst())
    }

    /// The same, in the few characters of the board's lane, `{name}` for
    /// the buddy's name: the first that fits is shown.
    public static func facts(_ kind: GestureKind, count: Int) -> [String] {
        switch kind {
        case .boop: count > 1 ? ["\(count) boops for {name}", "\(count) boops"] : ["someone booped {name}", "a boop from afar"]
        case .wave: count > 1 ? ["\(count) waves for {name}", "\(count) waves"] : ["{name} got a wave", "a wave from afar"]
        case .heart: count > 1 ? ["\(count) hearts for {name}", "\(count) hearts"] : ["a heart for {name}", "a heart from afar"]
        case .cheer: count > 1 ? ["\(count) cheers for you!", "\(count) cheers!"] : ["a cheer for you!"]
        }
    }
}

extension KeyedDecodingContainer {
    /// An array from the world server, leaving out each element that won't
    /// decode (a gesture, activity or region this Mac doesn't know yet)
    /// instead of failing the whole reply; nil when it's missing or null.
    func lenient<T: Decodable>(_ type: T.Type, forKey key: Key) throws -> [T]? {
        guard contains(key), try !decodeNil(forKey: key) else { return nil }
        var array = try nestedUnkeyedContainer(forKey: key)
        var out: [T] = []
        while !array.isAtEnd {
            if let value = try? array.decode(T.self) { out.append(value) } else { _ = try array.decode(Skipped.self) }
        }
        return out
    }
}

/// Any JSON value, read past.
private struct Skipped: Decodable {
    init(from decoder: Decoder) throws {}
}
