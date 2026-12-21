import Foundation
import MellowHarness

/// The weather where you are, with the temperature in degrees where it
/// matters. Its reader (`WeatherReader`) asks Open-Meteo, a free service
/// with no account, for the city you typed in Settings, and hands what it
/// says to `Watch`, which decides what to report. Only the city leaves
/// the Mac, then its coordinates.
public enum WeatherSource: SignalSource {
    public static let name = "weather"

    /// The fact hot and cold carry: the temperature, in whole degrees, as
    /// your Mac reads them (Celsius, or Fahrenheit in the US).
    public static let degrees = "degrees"

    static func weather(_ start: String, _ end: String, now: String, weight: Signal.Weight, ended: Signal.Weight? = nil,
                        prompt: Bool = false, facts: [String: Signal.Fact] = [:]) -> Signal.Entry {
        .condition(start: .init(.started, .you, weight, start, prompt: prompt), end: .init(.ended, .you, ended ?? weight, end, prompt: prompt),
                   now: now, longestMs: 24 * Signal.hourMs, facts: facts)
    }

    public static let entries: [String: Signal.Entry] = [
        // Rain and snow starting and stopping are news only right away.
        "rain": weather("It started raining.", "The rain stopped.", now: "raining", weight: .medium, prompt: true),
        "snow": weather("It started snowing.", "The snow stopped.", now: "snowing", weight: .medium, prompt: true),
        "hot": weather("It's hot out.", "The heat let up.", now: "hot out", weight: .medium, ended: .small, facts: [degrees: .number]),
        "cold": weather("It's cold out.", "The cold let up.", now: "cold out", weight: .medium, ended: .small, facts: [degrees: .number]),
    ]

    // MARK: Open-Meteo

    /// Where the weather is read: the city as you typed it, and where
    /// Open-Meteo found it, with the name and country it found, which
    /// Settings shows.
    public struct Place: Codable, Equatable, Sendable {
        public var city: String
        public var latitude: Double
        public var longitude: Double
        public var name: String?
        public var country: String?

        public init(city: String, latitude: Double, longitude: Double, name: String? = nil, country: String? = nil) {
            self.city = city
            self.latitude = latitude
            self.longitude = longitude
            self.name = name
            self.country = country
        }

        /// The place found, in words: "Paris, France".
        public var found: String {
            let name = name ?? city
            guard let country, !country.isEmpty, country != name else { return name }
            return "\(name), \(country)"
        }
    }

    /// What finding a city came to.
    public enum Lookup: Equatable, Sendable {
        case found(Place)
        case notFound
    }

    /// The weather now: its WMO code, and the temperature in degrees Celsius.
    public struct Reading: Equatable, Sendable {
        public var code: Int
        public var celsius: Double

        public init(code: Int, celsius: Double) {
            self.code = code
            self.celsius = celsius
        }
    }

    /// The question that finds a city: its name, and nothing else.
    public static func findURL(_ city: String) -> URL? {
        var c = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")
        c?.queryItems = [URLQueryItem(name: "name", value: city), URLQueryItem(name: "count", value: "1")]
        return c?.url
    }

    /// The question for the weather now at `place`: its coordinates, and
    /// nothing else.
    public static func nowURL(_ place: Place) -> URL? {
        var c = URLComponents(string: "https://api.open-meteo.com/v1/forecast")
        c?.queryItems = [URLQueryItem(name: "latitude", value: String(format: "%.4f", place.latitude)),
                         URLQueryItem(name: "longitude", value: String(format: "%.4f", place.longitude)),
                         URLQueryItem(name: "current", value: "temperature_2m,weather_code")]
        return c?.url
    }

    /// What Open-Meteo's answer to `findURL(city)` says: the place, or
    /// that there's none; nil for an answer it can't read.
    public static func lookup(_ data: Data, city: String) -> Lookup? {
        struct Answer: Decodable {
            struct Result: Decodable {
                var latitude: Double
                var longitude: Double
                var name: String?
                var country: String?
            }
            var results: [Result]?
        }
        guard let answer = try? JSONDecoder().decode(Answer.self, from: data) else { return nil }
        guard let first = answer.results?.first else { return .notFound }
        return .found(Place(city: city, latitude: first.latitude, longitude: first.longitude, name: first.name, country: first.country))
    }

    /// The reading in Open-Meteo's answer to `nowURL`; nil for none.
    public static func reading(_ data: Data) -> Reading? {
        struct Answer: Decodable {
            struct Current: Decodable {
                var temperature_2m: Double?
                var weather_code: Int?
            }
            var current: Current?
        }
        guard let now = (try? JSONDecoder().decode(Answer.self, from: data))?.current,
              let celsius = now.temperature_2m, let code = now.weather_code else { return nil }
        return Reading(code: code, celsius: celsius)
    }

    /// What a WMO weather code is to Boop: drizzle, rain, showers and
    /// thunderstorms are rain; snow and snow showers are snow.
    public static func kind(_ code: Int) -> String? {
        switch code {
        case 51...67, 80...82, 95...99: "rain"
        case 71...77, 85...86: "snow"
        default: nil
        }
    }

    // MARK: The watch

    /// What the reader saw, and the reports as the weather changes. Rain
    /// and snow start with the code, and stop only after two readings
    /// without it, so one dry quarter hour in a shower isn't its end;
    /// rain turning straight to snow, or back, ends the one as `unseen`
    /// (`replaced`), which says nothing of its own. It's hot from `hotAt`
    /// degrees Celsius and cold from `coldAt`, and each ends only once
    /// the temperature is back past it by `margin`, so a temperature on
    /// the edge doesn't start and end it at every look. What's true at
    /// the first reading, and the first after a time with no reading,
    /// was so before Boop looked: its start is `unseen`.
    public struct Watch: Sendable {
        public static let hotAt = 30.0, coldAt = 0.0, margin = 2.0
        /// Readings in a row without rain or snow that end it.
        public static let clearAfter = 2

        /// The degrees said in Fahrenheit, not Celsius.
        let fahrenheit: Bool
        /// The conditions open; for rain and snow, the readings in a row
        /// without it; whether a reading came since the last clear.
        var open: Set<String> = []
        var clear: [String: Int] = [:]
        var looked = false

        public init(fahrenheit: Bool = false) {
            self.fahrenheit = fahrenheit
        }

        /// The reports for a reading.
        public mutating func reports(_ r: Reading) -> [Signal.Report] {
            let kind = WeatherSource.kind(r.code)
            let facts = Signal.unseen(looked ? nil : "first look")
            looked = true
            let said = fahrenheit ? r.celsius * 9 / 5 + 32 : r.celsius
            let degrees = facts.merging([WeatherSource.degrees: .int(Int64(said.rounded()))]) { a, _ in a }
            var out: [Signal.Report] = []
            func set(_ name: String, _ on: Bool, facts: [String: JSONValue] = [:]) {
                guard on != open.contains(name) else { return }
                if on { open.insert(name) } else { open.remove(name) }
                clear[name] = nil
                out.append(Signal.Report(name, phase: on ? .start : .end, facts: facts)!)
            }
            for name in ["rain", "snow"] {
                if kind == name {
                    clear[name] = nil
                } else if open.contains(name) {
                    if kind != nil {
                        set(name, false, facts: Signal.unseen("replaced"))
                    } else {
                        clear[name, default: 0] += 1
                        if clear[name, default: 0] >= Self.clearAfter { set(name, false) }
                    }
                }
            }
            for name in ["rain", "snow"] where kind == name { set(name, true, facts: facts) }
            let hot = open.contains("hot") ? r.celsius > Self.hotAt - Self.margin : r.celsius >= Self.hotAt
            let cold = open.contains("cold") ? r.celsius < Self.coldAt + Self.margin : r.celsius <= Self.coldAt
            set("hot", hot, facts: hot ? degrees : [:])
            set("cold", cold, facts: cold ? degrees : [:])
            return out
        }

        /// The ends of whatever is open, unseen: no city, or no reading
        /// for a long while, and Boop can't tell what the weather does.
        public mutating func clearAll() -> [Signal.Report] {
            defer {
                open = []
                clear = [:]
                looked = false
            }
            return open.sorted().map { Signal.Report($0, phase: .end, facts: Signal.unseen("no reading"))! }
        }
    }
}
