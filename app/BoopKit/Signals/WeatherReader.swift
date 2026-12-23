import Foundation

/// The reader of the weather (`WeatherSource`): Standard's one call over
/// the network, to Open-Meteo, free and with no account. The runtime hands
/// it the city you typed, or the one guessed (`AppSettings.weatherAt`), with
/// where it is if that's known; with none it asks nothing at all. A new city is found once,
/// its name the only thing sent, and what that came to goes back to the
/// runtime, which keeps it (`AppSettings.weatherPlace`, `weatherNotFound`)
/// and hands the place back; then every `every` it asks for the weather
/// now at those coordinates. One that fails waits for the next turn: no
/// retries, no other parameter. What's open ends, unseen, with no city,
/// another city, or no reading for `staleMs`.
public final class WeatherReader: ReadingSource, @unchecked Sendable {
    public let source: any SignalSource.Type = WeatherSource.self
    /// Asks for `URL` and hands back its body, or nil for any failure.
    public typealias Fetch = @Sendable (URL, @escaping @Sendable (Data?) -> Void) -> Void
    /// Hears what finding a city came to, on the reader's queue.
    public typealias Found = @Sendable (_ city: String, WeatherSource.Lookup) -> Void

    /// Everything else lives on the ticker's queue.
    private let ticker = Ticker("boop.weather", every: 60)
    private var watch: WeatherSource.Watch
    private var report: (@Sendable (Signal.Report) -> Void)?
    private let fetch: Fetch
    private let log: @Sendable (String) -> Void
    /// The city and its place, as the runtime last said; who hears a
    /// city found.
    private var city: String?
    private var place: WeatherSource.Place?
    private var found: Found?
    /// The last question and when; the city whose weather last came, and
    /// when; whether an answer is awaited.
    private var asked: (url: URL, at: Int64)?
    private var read: (city: String, at: Int64)?
    private var waiting = false
    private let reads = ReadingFlag()
    private let clock: @Sendable () -> Int64

    /// How often it asks the same question; it looks every minute.
    public static let every: Int64 = 15 * 60_000
    /// With no reading for this long, Boop can't tell what the weather does.
    public static let staleMs: Int64 = 60 * 60_000
    /// How long one question may take.
    public static let timeout: TimeInterval = 15

    /// `fahrenheit`: the degrees as the Mac's region reads them.
    public init(log: @escaping @Sendable (String) -> Void,
                fahrenheit: Bool = Locale.current.measurementSystem == .us, clock: @escaping @Sendable () -> Int64 = Runtime.steadyClock(),
                fetch: @escaping Fetch = WeatherReader.network) {
        self.log = log
        self.clock = clock
        self.fetch = fetch
        watch = WeatherSource.Watch(fahrenheit: fahrenheit)
    }

    public func start(report: @escaping @Sendable (Signal.Report) -> Void) {
        ticker.queue.async { [self] in self.report = report }
        ticker.start { [weak self] in
            guard let self else { return }
            look(at: clock())
        }
    }

    public func stop() {
        ticker.stop { [reads] in reads.set(false) }
    }

    /// While a city is set and its weather last came.
    public var reading: Bool { reads.on }

    /// The city to read, nil for none, and where it was found, nil while
    /// it isn't: the runtime's, at start and whenever it changes. A change
    /// is a look at once. `found` hears what finding a new city came to.
    public func setCity(_ city: String?, place: WeatherSource.Place?, found: @escaping Found) {
        ticker.queue.async { [self] in
            self.found = found
            let place = place?.city == city ? place : nil
            guard city != self.city || place != self.place else { return }
            self.city = city
            self.place = place
            look(at: clock())
        }
    }

    /// A look now, on `queue`, as the timer's: for tests.
    func lookNow() {
        ticker.queue.sync { look(at: clock()) }
    }

    /// One look, on the ticker's queue: what's open ends if the city
    /// changed or the weather is stale; then the city is found if it's
    /// new, or its weather asked for if it's due.
    private func look(at now: Int64) {
        guard !ticker.stopped, let report else { return }
        if let read, read.city != city || now - read.at >= Self.staleMs {
            self.read = nil
            reads.set(false)
            for r in watch.clearAll() { report(r) }
        }
        guard let city, !waiting else { return }
        let place = place
        guard let url = place.flatMap(WeatherSource.nowURL) ?? WeatherSource.findURL(city) else { return }
        if let asked, asked.url == url, now - asked.at < Self.every { return }
        asked = (url, now)
        waiting = true
        fetch(url) { [weak self] data in
            self?.ticker.queue.async { [weak self] in
                guard let self else { return }
                waiting = false
                // The city may have changed while it asked.
                guard !ticker.stopped, self.city == city, self.place == place else { return }
                guard place != nil else {
                    guard let lookup = data.flatMap({ WeatherSource.lookup($0, city: city) }) else {
                        return log("weather: no answer from Open-Meteo")
                    }
                    if lookup == .notFound { log("weather: Open-Meteo didn't find the city") }
                    found?(city, lookup)
                    return
                }
                guard let reading = data.flatMap(WeatherSource.reading) else {
                    reads.set(false)
                    return log("weather: no answer from Open-Meteo")
                }
                read = (city, now)
                reads.set(true)
                for r in watch.reports(reading) { report(r) }
            }
        }
    }

    /// The one session for every question: no cookies, no cache, a
    /// timeout, and headers that say nothing of the Mac or its language.
    static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = timeout
        config.timeoutIntervalForResource = timeout
        config.httpShouldSetCookies = false
        config.urlCache = nil
        config.httpAdditionalHeaders = ["User-Agent": "Boop", "Accept-Language": "en"]
        return URLSession(configuration: config)
    }()

    /// The real question over the network: only a 200's body.
    public static let network: Fetch = { url, done in
        session.dataTask(with: url) { data, response, _ in
            done((response as? HTTPURLResponse)?.statusCode == 200 ? data : nil)
        }.resume()
    }
}
