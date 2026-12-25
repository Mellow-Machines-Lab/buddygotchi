import Foundation
import MellowHarness
import XCTest
@testable import BoopKit

/// The world of buddies on the Mac: what leaves it, the wire's fixtures,
/// the gestures' limits, and `WorldLink` against a server that answers
/// from here. Nothing here reaches a real server.
final class WorldTests: XCTestCase {
    static var fixtures: URL { CharacterPackTests.repo.appendingPathComponent("internal/world/fixtures") }

    func fixture(_ name: String) throws -> Data { try Data(contentsOf: Self.fixtures.appendingPathComponent(name)) }

    func keys(_ data: Data) throws -> Set<String> {
        Set(try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any]).keys)
    }

    static let state = World.State(seq: 1, name: "Mochi", level: 12, utcOffset: 60, activity: .testing,
                                   day: "2026-11-08", xpToday: 82, added: .init(turns: 3, testsPassed: 2, ships: 0, linesChanged: 140))

    /// What leaves the Mac, and nothing else (documentation/architecture.md#privacy,
    /// documentation/behaviour.md#growth): the name and level, the UTC offset, one of six
    /// activities, the day's XP, the counts, the days in a row and the colour. A new field, kept or sent, fails here, whatever
    /// its coding key: no country, no time zone name, nothing of the work.
    func testOnlyTheseFieldsEverLeaveTheMac() throws {
        let sent = try JSONEncoder().encode(Self.state)
        let sentKeys = try keys(sent)
        XCTAssertEqual(sentKeys, ["seq", "name", "level", "utc_offset", "activity", "day", "xp_today", "added", "days_in_a_row", "color"])
        let added = try XCTUnwrap((try JSONSerialization.jsonObject(with: sent) as? [String: Any])?["added"] as? [String: Any])
        XCTAssertEqual(Set(added.keys), ["turns", "tests_passed", "ships", "lines_changed"])
        XCTAssertEqual(Mirror(reflecting: Self.state).children.compactMap(\.label),
                       ["seq", "name", "level", "utcOffset", "activity", "day", "xpToday", "added", "daysInARow", "color"])
        XCTAssertEqual(Mirror(reflecting: World.Counts()).children.compactMap(\.label), ["turns", "testsPassed", "ships", "linesChanged"])
        XCTAssertEqual(World.Activity.allCases.map(\.rawValue), ["coding", "testing", "shipping", "waiting", "idle", "asleep"])
        // The server's example of a send has these keys exactly.
        let fixtureKeys = try keys(fixture("buddy-state.json"))
        XCTAssertEqual(fixtureKeys, sentKeys)
    }

    /// The server's examples decode as the Mac reads them, so the two can't drift.
    func testTheWiresFixturesDecode() throws {
        let state = try JSONDecoder().decode(World.State.self, from: fixture("buddy-state.json"))
        XCTAssertEqual(state.utcOffset, 60)
        XCTAssertEqual(state.added.linesChanged, 140)
        let reply = try JSONDecoder().decode(World.Reply.self, from: fixture("buddy-reply.json"))
        XCTAssertEqual(reply.gestures, [World.Gesture(kind: .boop, fromRegion: .asiaOceania, at: "2026-11-08T16:58:12Z",
                                                      from: .init(id: "9a1d4e22-7c3b-4b8e-8f20-5d6a1c9e7b02", name: "Bean"))])
        // One gesture with its sender is said by name; several, as before.
        let e = WorldGestures.event([(.wave, 1)], sender: .init(id: "b2", name: "Bean"), at: 0)
        XCTAssertEqual(e["from_name"]?.string, "Bean")
        XCTAssertEqual(World.sentence([(.wave, 1)], from: .europeAfrica, by: "Bean", held: false, name: "Mochi"), "Bean waved at Mochi.")
        XCTAssertEqual(World.sentence([(.wave, 1)], from: .europeAfrica, held: false, name: "Mochi"), "Someone in Europe or Africa waved at Mochi.")
        XCTAssertEqual(reply.lastWeek, World.Place(week: "2026-11-02", place: 2, xp: 512, of: 40))
        XCTAssertEqual(reply.near?.place, WeatherSource.Place(city: "São Paulo", latitude: -23.5, longitude: -46.6))
        let league = try JSONDecoder().decode(World.League.self, from: fixture("league.json"))
        XCTAssertEqual(league.awake, 214)
        XCTAssertEqual(league.rows.map(\.name), ["Bean", "Nori"])
        XCTAssertEqual(league.me?.ahead?.by, 37)
        XCTAssertEqual(league.lastWeek?.place, 2)
        XCTAssertNotNil(league.ends)
        // The Today board: each buddy's own day, the crown, my place.
        XCTAssertEqual(league.today?.rows.map(\.name), ["Nori", "Bean"])
        XCTAssertEqual(league.today?.rows.first?.xp, 164)
        XCTAssertEqual(league.today?.crown, .init(day: "2026-11-23", id: "3f8c2a10-6b1e-4d6f-9a51-2c7e8b0d4f11", name: "Bean", xp: 236))
        XCTAssertEqual(league.today?.me?.xp, 96)
        XCTAssertEqual(league.today?.me?.ahead?.by, 24)
        XCTAssertEqual(league.rows.first?.xp, 512, "the week's XP on the league's rows")
        let old = try JSONDecoder().decode(World.League.self, from: Data(#"{"week":"2026-11-23","ends_at":"2026-11-30T00:00:00Z","total":1,"awake":1,"rows":[]}"#.utf8))
        XCTAssertNil(old.today, "a server with no Today board")
        let buddy = try JSONDecoder().decode(World.Profile.self, from: fixture("buddy.json"))
        XCTAssertEqual(buddy.medals, .init(gold: 3, silver: 1, bronze: 0))
        XCTAssertEqual(buddy.region, .asiaOceania)
        XCTAssertEqual(buddy.between?.fromThem?.kind, "wave")
        XCTAssertNil(buddy.between?.fromYou)
        XCTAssertEqual([buddy.today.xp, buddy.today.place], [96, 3])
    }

    /// A server newer than this Mac: a gesture, activity or region it
    /// doesn't know leaves out that one gesture or buddy, not the reply.
    func testWhatThisMacDoesntKnowYetIsLeftOut() throws {
        let reply = try JSONDecoder().decode(World.Reply.self, from: Data(#"""
            {"ok":true,"gestures":[{"kind":"hug","at":"2026-11-08T16:58:12Z"},
             {"kind":"wave","from_region":"antarctica","at":"2026-11-08T16:59:00Z"}]}
            """#.utf8))
        XCTAssertEqual(reply.gestures, [World.Gesture(kind: .wave, fromRegion: nil, at: "2026-11-08T16:59:00Z")])
        XCTAssertNil(reply.near, "a server that says nothing of where")
        let league = try JSONDecoder().decode(World.League.self, from: Data(#"""
            {"week":"2026-11-23","ends_at":"2026-11-30T00:00:00Z","total":2,"awake":1,"with_xp":2,
             "rows":[{"place":1,"id":"a","name":"A","level":1,"color":0,"activity":"dancing","xp_week":9},
                     {"place":2,"id":"b","name":"B","level":2,"color":0,"activity":"coding","xp_week":5}]}
            """#.utf8))
        XCTAssertEqual(league.rows.map(\.id), ["b"])
    }

    /// A send kept over a quit counted what this launch never had: what's
    /// left once it's answered is nothing, never less.
    func testCountsNeverGoUnderNothing() {
        let left = World.Counts(turns: 1) - World.Counts(turns: 3, ships: 1)
        XCTAssertEqual(left, World.Counts())
    }

    /// A send the server refuses can't go again as it was: the next is new.
    func testARefusedSendIsntSentAgainAsItWas() throws {
        let world = link()
        tick(world, 0)
        world.heard(Event(at: 0, source: .claude, type: .turn, phase: .end, specificType: "Stop", session: "s"), at: 0)
        Stub.answer = { method, _ in method == "PUT" ? (400, #"{"error":"bad_request"}"#) : (200, "{}") }
        tick(world, 1_000)
        let first = try XCTUnwrap(Stub.seen.last?.body)
        Stub.answer = { _, _ in (200, #"{"ok":true}"#) }
        tick(world, 1_000 + WorldLink.heartbeatMs + WorldLink.backoffMs)
        let again = try XCTUnwrap(Stub.seen.last?.body)
        XCTAssertEqual(again["seq"] as? Int, (first["seq"] as? Int).map { $0 + 1 }, "a new seq")
    }

    /// The send before a quit asks the server to keep the gestures waiting:
    /// the app won't live to play them.
    func testTheQuitsSendKeepsTheGestures() throws {
        let client = client()
        let request = client.request("PUT", "v1/buddies/me", query: [URLQueryItem(name: "keep_gestures", value: "1")], key: "k", body: nil)
        XCTAssertEqual(request.url?.absoluteString, "http://world.test/v1/buddies/me?keep_gestures=1")
        XCTAssertEqual(client.request("PUT", "v1/buddies/me", key: "k", body: nil).url?.absoluteString, "http://world.test/v1/buddies/me")
    }

    /// A name the Mac takes is one the world shows: the server's
    /// NAME_MAX is BuddyName.maxLength.
    func testTheWorldsLongestNameIsTheMacs() throws {
        let names = try String(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../world/src/names.ts").standardized, encoding: .utf8)
        XCTAssertTrue(names.contains("export const NAME_MAX = \(BuddyName.maxLength);"))
    }

    /// The regions' edges are the server's (internal/world/src/regions.ts).
    func testTheRegionsAreTheServers() {
        XCTAssertEqual(World.Region(offset: -720), .americas)
        XCTAssertEqual(World.Region(offset: -120), .americas)
        XCTAssertEqual(World.Region(offset: -105), .europeAfrica)
        XCTAssertEqual(World.Region(offset: 180), .europeAfrica)
        XCTAssertEqual(World.Region(offset: 195), .asiaOceania)
        XCTAssertEqual(World.Region(offset: 840), .asiaOceania)
        XCTAssertNil(World.Region(offset: nil))
    }

    /// The words: one buddy by its region, several counted, and what waited.
    func testTheSentences() {
        XCTAssertEqual(World.sentence([(.boop, 1)], from: .europeAfrica, held: false, name: "Mochi"),
                       "Someone in Europe or Africa booped Mochi.")
        XCTAssertEqual(World.sentence([(.cheer, 3)], from: nil, held: false, name: "Mochi"), "3 buddies cheered your ship.")
        XCTAssertEqual(World.sentence([(.boop, 2), (.cheer, 1)], from: nil, held: true, name: "Mochi"),
                       "While you were away, 2 buddies booped Mochi and one cheered your ship.")
        for kind in World.GestureKind.allCases {
            for n in [1, 3, 12] {
                XCTAssertNotNil(Narration.fit(World.facts(kind, count: n), name: "Mochi"), "\(kind) x\(n) fits the lane")
            }
        }
    }

    /// Pins `WorldGestures`' limits: what one reply brings is one moment;
    /// at most 3 moments of boops, waves and hearts an hour play, the rest
    /// logged as not playing; one ship's cheers are one moment, and more
    /// within 30 minutes don't play.
    func testAtMostThreeAnHourAndOneMomentForCheers() {
        XCTAssertEqual(WorldGestures.perHour, 3)
        XCTAssertEqual(WorldGestures.cheerWindowMs, 30 * 60_000)
        var g = WorldGestures()
        let boop = World.Gesture(kind: .boop, fromRegion: .americas, at: "")
        let first = g.arrived([boop, boop, boop, boop], quiet: false, at: 0)
        XCTAssertEqual(first.count, 1, "one reply, one moment")
        XCTAssertEqual(first.first?["count"]?.int, 4)
        XCTAssertNil(first.first?["plays"])
        XCTAssertNil(first.first?["from_region"], "four buddies, no one region")
        let plays = (1...3).map { g.arrived([boop], quiet: false, at: Int64($0) * 60_000).map { $0["plays"]?.bool != false } }
        XCTAssertEqual(plays, [[true], [true], [false]])
        XCTAssertEqual(g.arrived([boop], quiet: false, at: 60 * 60_000).map { $0["plays"]?.bool != false }, [true], "an hour on")
        let cheer = World.Gesture(kind: .cheer, fromRegion: nil, at: "")
        let cheers = g.arrived([cheer, cheer, cheer], quiet: false, at: 0)
        XCTAssertEqual(cheers.count, 1, "one moment")
        XCTAssertEqual(cheers.first?["count"]?.int, 3)
        XCTAssertEqual(g.arrived([cheer], quiet: false, at: 10 * 60_000).first?["plays"]?.bool, false)
        XCTAssertNil(g.arrived([cheer], quiet: false, at: 41 * 60_000).first?["plays"], "a new ship's")
    }

    /// A wave, a heart and a boop in one reply, with a cheer inside its
    /// window: the cheer is logged as not playing, then one moment for the
    /// rest, last, so it's the one the brain answers.
    func testGesturesThatComeTogetherPlayAsOne() {
        var g = WorldGestures()
        let cheer = World.Gesture(kind: .cheer, fromRegion: nil, at: "")
        _ = g.arrived([cheer], quiet: false, at: 0)
        let came = g.arrived([World.Gesture(kind: .wave, fromRegion: .europeAfrica, at: ""), cheer,
                              World.Gesture(kind: .heart, fromRegion: .americas, at: ""),
                              World.Gesture(kind: .boop, fromRegion: .americas, at: "")], quiet: false, at: 60_000)
        XCTAssertEqual(came.map { $0["plays"]?.bool != false }, [false, true])
        XCTAssertEqual(WorldGestures.counts(of: came[1]).map { "\($0.0)\($0.1)" }, ["boop1", "wave1", "heart1"])
        let rig = CoreRig()
        rig.pipeline.world(came, at: rig.now)
        let log = rig.pipeline.harness.log.view(now: rig.now)
        let logged = log.events.filter { $0.type == .world }
        XCTAssertEqual(logged.count, 2)
        XCTAssertNotNil(rig.view.hold(logged[0], log, needsYou: { nil }), "the cheer: the World tab counts it")
        XCTAssertNil(rig.view.hold(logged[1], log, needsYou: { nil }))
    }

    /// At night or while you're away, gestures wait, and come back as one
    /// line that plays when you're here in the day.
    func testAtNightTheyWaitForTheMorning() throws {
        var g = WorldGestures()
        let boop = World.Gesture(kind: .boop, fromRegion: .asiaOceania, at: "")
        let cheer = World.Gesture(kind: .cheer, fromRegion: nil, at: "")
        XCTAssertEqual(g.arrived([boop, boop, cheer], quiet: true, at: 0), [])
        let morning = g.release(at: 8 * 3_600_000)
        XCTAssertEqual(morning.count, 1)
        XCTAssertEqual(morning.first?["held"]?.bool, true)
        XCTAssertEqual(WorldGestures.counts(of: morning[0]).map { "\($0.0.rawValue) \($0.1)" }, ["boop 2", "cheer 1"])
        XCTAssertEqual(g.release(at: 9 * 3_600_000), [], "once")
        let rig = CoreRig()
        rig.pipeline.world(morning, at: rig.now)
        let logged = try XCTUnwrap(rig.pipeline.harness.log.view(now: rig.now).events.last { $0.type == .world })
        XCTAssertEqual(rig.pipeline.harness.line(logged.seq)?.text,
                       "While you were away, 2 buddies booped \(CharacterPack.active.name) and one cheered your ship.")
    }

    // MARK: WorldLink against a server that answers from here

    /// The requests the stub saw, and what it answers.
    final class Stub: URLProtocol, @unchecked Sendable {
        nonisolated(unsafe) static var seen: [(method: String, path: String, body: [String: Any]?, auth: String?)] = []
        nonisolated(unsafe) static var answer: (String, String) -> (Int, String) = { _, _ in (200, "{}") }
        static let lock = NSLock()

        override class func canInit(with request: URLRequest) -> Bool { true }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
        override func startLoading() {
            var data = request.httpBody
            if data == nil, let stream = request.httpBodyStream {
                stream.open()
                var bytes = Data(), buffer = [UInt8](repeating: 0, count: 4096)
                while stream.hasBytesAvailable { let n = stream.read(&buffer, maxLength: 4096); if n <= 0 { break }; bytes.append(buffer, count: n) }
                stream.close()
                data = bytes
            }
            let body = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
            let method = request.httpMethod ?? "GET", path = request.url?.path ?? ""
            Self.lock.withLock { Self.seen.append((method, path, body, request.value(forHTTPHeaderField: "Authorization"))) }
            let (status, json) = Self.answer(method, path)
            let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil,
                                           headerFields: status == 429 ? ["Retry-After": "20"] : [:])!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(json.utf8))
            client?.urlProtocolDidFinishLoading(self)
        }
        override func stopLoading() {}
    }

    var dir: URL!
    let queue = DispatchQueue(label: "world-test")

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("boop-world-\(UUID().uuidString.prefix(8))")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        Stub.seen = []
        setUpStubs()
    }

    func setUpStubs() {
        Stub.answer = { method, path in
            switch (method, path) {
            case ("POST", "/v1/buddies"): (201, #"{"id":"b1","key":"k1","name":"Mochi","name_ok":true}"#)
            case ("PUT", "/v1/buddies/me"):
                (200, #"{"ok":true,"name":"Mochi","name_ok":true,"name_hidden":false,"gestures":[{"kind":"boop","from_region":"americas","at":"x"}]}"#)
            case ("GET", "/v1/league"): (200, String(data: try! Data(contentsOf: WorldTests.fixtures.appendingPathComponent("league.json")), encoding: .utf8)!)
            default: (200, #"{"ok":true,"gestures":[]}"#)
            }
        }
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: dir) }

    func link() -> WorldLink {
        WorldLink(client: client(), stateDir: dir)
    }

    static let me = WorldLink.Now(name: "Mochi", level: 2, utcOffset: 60, activity: .coding, day: "2026-11-08", xpToday: 40)

    /// Every client the test made, for `settle` to wait on.
    var clients: [WorldClient] = []
    func client() -> WorldClient {
        let made = WorldClient(base: URL(string: "http://world.test")!, queue: queue, protocols: [Stub.self])
        clients.append(made)
        return made
    }

    /// Waits until every call's answer has landed on the queue, and any call
    /// that answer started has too: no fixed wait.
    func settle() {
        let deadline = Date().addingTimeInterval(5)
        while Date() < deadline {
            queue.sync {}
            if clients.allSatisfy({ $0.inFlight == 0 }) {
                queue.sync {}
                if clients.allSatisfy({ $0.inFlight == 0 }) { return }
            }
            usleep(500)
        }
        XCTFail("the world's calls never settled")
    }

    /// Last week's place comes in a send's reply and is told once, as a
    /// `league` world event: not while quiet, and not again for the same week
    /// (documentation/behaviour.md#growth).
    func testLastWeeksPlaceIsToldOnce() throws {
        Stub.answer = { method, path in
            switch (method, path) {
            case ("POST", "/v1/buddies"): (201, #"{"id":"b1","key":"k1","name":"Mochi","name_ok":true}"#)
            case ("PUT", "/v1/buddies/me"):
                (200, #"{"ok":true,"name":"Mochi","gestures":[],"last_week":{"week":"2026-11-16","place":2,"xp":512,"of":40}}"#)
            default: (200, #"{"ok":true,"gestures":[]}"#)
            }
        }
        let world = link()
        var events: [Event] = []
        world.onEvents = { events += $0 }
        queue.sync { world.tick(Self.me, on: true, quiet: true, today: "2026-11-08", at: 0) }
        settle()
        queue.sync { world.tick(Self.me, on: true, quiet: true, today: "2026-11-08", at: 1_000) }
        settle()
        XCTAssertTrue(events.isEmpty, "quiet: it waits")
        XCTAssertEqual(world.status.lastWeek?.place, 2)
        // Free as it was asked for, held as the reply lands.
        world.quietNow = { true }
        var later = Self.me
        later.activity = .coding
        queue.sync { world.tick(later, on: true, quiet: false, today: "2026-11-08", at: 12_000) }
        settle()
        XCTAssertTrue(events.isEmpty, "held meanwhile: it waits")
        world.quietNow = { false }
        later.activity = .testing
        queue.sync { world.tick(later, on: true, quiet: false, today: "2026-11-08", at: 20_000) }
        settle()
        XCTAssertEqual(events.map(\.specificType), [World.leagueKind])
        XCTAssertEqual(events.first?["place"]?.int, 2)
        queue.sync { world.tick(Self.me, on: true, quiet: false, today: "2026-11-08", at: 40_000) }
        settle()
        XCTAssertEqual(events.count, 1, "once a week")
        XCTAssertEqual(World.leagueSign(place: 2, xp: 512), "2nd, 512 XP last week")
        XCTAssertEqual([1, 2, 3, 4, 11, 22].map(World.ordinal), ["1st", "2nd", "3rd", "4th", "11th", "22nd"])
        XCTAssertEqual([1, 2, 3, 4].map(World.medal), [.gold, .silver, .bronze, nil])
    }

    /// Off, or before onboarding's world screen, nothing at all is sent;
    /// on, it joins, keeps its key readable only by you, and sends.
    func testNothingIsSentUntilItsOn() throws {
        let world = link()
        queue.sync { world.tick(Self.me, on: false, quiet: false, today: "2026-11-08", at: 0) }
        settle()
        XCTAssertTrue(Stub.seen.isEmpty)
        queue.sync { world.tick(Self.me, on: true, quiet: false, today: "2026-11-08", at: 1_000) }
        settle()
        XCTAssertEqual(Stub.seen.map { "\($0.method) \($0.path)" }, ["POST /v1/buddies"])
        XCTAssertEqual(Set(Stub.seen[0].body?.keys.map { $0 } ?? []), ["name", "utc_offset"], "no country, no time zone")
        let attributes = try FileManager.default.attributesOfItem(atPath: dir.appendingPathComponent(WorldLink.fileName).path)
        XCTAssertEqual((attributes[.posixPermissions] as? NSNumber)?.intValue, 0o600)
        queue.sync { world.tick(Self.me, on: true, quiet: false, today: "2026-11-08", at: 2_000) }
        settle()
        let send = try XCTUnwrap(Stub.seen.last)
        XCTAssertEqual("\(send.method) \(send.path)", "PUT /v1/buddies/me")
        XCTAssertEqual(send.auth, "Bearer k1")
        XCTAssertEqual(Set(send.body?.keys.map { $0 } ?? []), ["seq", "name", "level", "utc_offset", "activity", "day", "xp_today", "added", "days_in_a_row", "color"])
    }

    /// Switched off, the buddy leaves: the server deletes it, its key and what
    /// waited go, and nothing else is sent or fetched. With no answer it's
    /// tried again, by a later launch too. On again, it joins as new.
    func testSwitchedOffItLeavesTheWorld() throws {
        let key = dir.appendingPathComponent(WorldLink.fileName).path
        var world = link()
        tick(world, 0)
        tick(world, 1_000)
        XCTAssertTrue(FileManager.default.fileExists(atPath: key))
        // The server can't be reached: the key stays, for the next try.
        Stub.answer = { _, _ in (503, "{}") }
        Stub.seen = []
        queue.sync {
            world.off = true
            world.tick(Self.me, on: false, quiet: false, today: "2026-11-08", at: 20_000)
        }
        settle()
        XCTAssertEqual(calls(), ["DELETE /v1/buddies/me"])
        XCTAssertEqual(Stub.seen.last?.auth, "Bearer k1")
        XCTAssertTrue(FileManager.default.fileExists(atPath: key))
        // The next launch leaves.
        setUpStubs()
        Stub.seen = []
        world = link()
        var events: [Event] = []
        world.onEvents = { events += $0 }
        for at in [Int64(0), 60_000, 1_200_000] {
            queue.sync {
                world.off = true
                world.tab(open: true, at: at)
                world.tick(Self.me, on: false, quiet: false, today: "2026-11-08", at: at)
            }
            settle()
        }
        XCTAssertEqual(calls(), ["DELETE /v1/buddies/me"], "once, and nothing is fetched")
        XCTAssertFalse(FileManager.default.fileExists(atPath: key))
        XCTAssertFalse(world.status.joined)
        XCTAssertEqual(events, [])
        queue.sync {
            world.tab(open: false, at: 1_300_000)
            world.off = false
        }
        Stub.seen = []
        tick(world, 1_300_000)
        XCTAssertEqual(calls(), ["POST /v1/buddies"])
    }

    /// Switched off with a send on its way: what its reply brings isn't told.
    func testAReplyAfterTheSwitchIsntTold() throws {
        let world = link()
        var events: [Event] = []
        world.onEvents = { events += $0 }
        tick(world, 0)
        queue.sync {
            world.tick(Self.me, on: true, quiet: false, today: "2026-11-08", at: 1_000)
            world.off = true
        }
        settle()
        XCTAssertEqual(events, [])
    }

    /// "Not now" and the switch are one setting, kept over a restart. A file
    /// from before it keeps its buddy in the world.
    func testNotNowIsKept() throws {
        var settings = AppSettings()
        XCTAssertFalse(settings.worldOn, "before the screen")
        settings.answerWorld(join: false)
        try settings.save(to: dir)
        XCTAssertFalse(AppSettings.load(from: dir).worldOn)
        XCTAssertTrue(AppSettings.load(from: dir).worldOff)
        settings.answerWorld(join: true)
        try settings.save(to: dir)
        XCTAssertTrue(AppSettings.load(from: dir).worldOn)
        try Data(#"{"volume":6,"world":false,"worldShown":true}"#.utf8).write(to: dir.appendingPathComponent(AppSettings.file))
        XCTAssertTrue(AppSettings.load(from: dir).worldOn)
    }

    /// It sends on a change, not on a clock: the same state again waits for
    /// the heartbeat; a change of activity goes at once, but never within
    /// 10 s of the last; the counts wait up to 3 minutes; gestures in the
    /// reply become events.
    func testItSendsOnChangeAndTheRepliesGesturesBecomeEvents() throws {
        let world = link()
        var events: [Event] = []
        world.onEvents = { events += $0 }
        queue.sync { world.tick(Self.me, on: true, quiet: false, today: "2026-11-08", at: 0) }
        settle()
        queue.sync { world.tick(Self.me, on: true, quiet: false, today: "2026-11-08", at: 1_000) }
        settle()
        func sends() -> Int { Stub.seen.filter { $0.method == "PUT" }.count }
        XCTAssertEqual(sends(), 1)
        XCTAssertEqual(events.map(\.type), [.world])
        XCTAssertEqual(events.first?.specificType, "boop")
        XCTAssertEqual(world.status.today.count, 1)
        queue.sync { world.tick(Self.me, on: true, quiet: false, today: "2026-11-08", at: 60_000) }
        settle()
        XCTAssertEqual(sends(), 1, "nothing changed")
        var testing = Self.me
        testing.activity = .testing
        queue.sync { world.tick(testing, on: true, quiet: false, today: "2026-11-08", at: 65_000) }
        settle()
        XCTAssertEqual(sends(), 2, "a change of activity, at once")
        var coding = testing
        coding.activity = .coding
        queue.sync { world.tick(coding, on: true, quiet: false, today: "2026-11-08", at: 70_000) }
        settle()
        XCTAssertEqual(sends(), 2, "not within 10 s")
        queue.sync { world.tick(coding, on: true, quiet: false, today: "2026-11-08", at: 75_000) }
        settle()
        XCTAssertEqual(sends(), 3)
        queue.sync {
            world.heard(Event(at: 0, source: .claude, type: .turn, phase: .end, specificType: "Stop", session: "s"), at: 80_000)
            world.tick(coding, on: true, quiet: false, today: "2026-11-08", at: 81_000)
        }
        settle()
        XCTAssertEqual(sends(), 3, "counts wait")
        queue.sync { world.tick(coding, on: true, quiet: false, today: "2026-11-08", at: 80_000 + WorldLink.countsWaitMs) }
        settle()
        XCTAssertEqual(sends(), 4)
        XCTAssertEqual((Stub.seen.last?.body?["added"] as? [String: Int])?["turns"], 1)
        queue.sync { world.tick(coding, on: true, quiet: false, today: "2026-11-08", at: 80_000 + WorldLink.countsWaitMs + WorldLink.heartbeatMs) }
        settle()
        XCTAssertEqual(sends(), 5, "the heartbeat")
        XCTAssertEqual((Stub.seen.last?.body?["added"] as? [String: Int])?["turns"], 0, "counted once")
    }

    /// Asleep at once on a lock, even within 10 s; the World tab fetches the
    /// world only while it's open.
    func testSleepAndFetch() throws {
        let world = link()
        queue.sync { world.tick(Self.me, on: true, quiet: false, today: "2026-11-08", at: 0) }
        settle()
        queue.sync { world.tick(Self.me, on: true, quiet: false, today: "2026-11-08", at: 1_000) }
        settle()
        queue.sync { world.sleep(Self.me, on: true, at: 2_000) }
        settle()
        XCTAssertEqual(Stub.seen.last?.body?["activity"] as? String, "asleep")
        XCTAssertFalse(Stub.seen.contains { $0.path == "/v1/league" })
        queue.sync { world.tab(open: true, at: 3_000) }
        settle()
        XCTAssertEqual(world.status.league?.awake, 214)
        let fetched = Stub.seen.filter { $0.path == "/v1/league" }.count
        queue.sync { world.tab(open: false, at: 4_000) }
        queue.sync { world.tick(Self.me, on: true, quiet: false, today: "2026-11-08", at: 100_000) }
        settle()
        XCTAssertEqual(Stub.seen.filter { $0.path == "/v1/league" }.count, fetched, "closed: no fetch")
        XCTAssertEqual(world.status.league?.awake, 214, "closed: it's kept, to open with")
        XCTAssertEqual(Stub.seen.filter { $0.method == "PUT" }.last?.body?["activity"] as? String, "asleep",
                       "still asleep while locked: a tick doesn't wake it")
        queue.sync { world.checkGestures(on: true, quiet: false, at: 110_000) }
        settle()
        queue.sync { world.tick(Self.me, on: true, quiet: false, today: "2026-11-08", at: 120_000) }
        settle()
        XCTAssertEqual(Stub.seen.filter { $0.method == "PUT" }.last?.body?["activity"] as? String, "coding", "awake once you're back")
        // Open again it's there at once, and fetched afresh; an old one isn't shown.
        queue.sync {
            world.tab(open: true, at: 130_000)
            XCTAssertEqual(world.status.league?.awake, 214)
        }
        settle()
        XCTAssertEqual(Stub.seen.filter { $0.path == "/v1/league" }.count, fetched + 1)
        queue.sync {
            world.tab(open: false, at: 140_000)
            world.tab(open: true, at: 130_000 + WorldLink.leagueKeptMs + 1)
            XCTAssertNil(world.status.league, "too old to show")
        }
        settle()
    }

    /// A retry the server already counted kept the first try's body, so
    /// the state goes again with the next seq.
    func testADuplicateSendsTheStateAgain() throws {
        let world = link()
        queue.sync { world.tick(Self.me, on: true, quiet: false, today: "2026-11-08", at: 0) }
        settle()
        Stub.answer = { method, _ in method == "PUT" ? (200, #"{"ok":true,"duplicate":true,"gestures":[]}"#) : (200, "{}") }
        queue.sync { world.tick(Self.me, on: true, quiet: false, today: "2026-11-08", at: 1_000) }
        settle()
        setUpStubs()
        queue.sync { world.tick(Self.me, on: true, quiet: false, today: "2026-11-08", at: 12_000) }
        settle()
        let seqs = Stub.seen.filter { $0.method == "PUT" }.compactMap { $0.body?["seq"] as? Int }
        XCTAssertEqual(seqs, [1, 2])
    }

    /// One ship's cheers are one moment, but steady cheers can't keep a
    /// later ship's from playing: the window starts at the one that played.
    func testCheersDontSlideTheirWindow() {
        var g = WorldGestures()
        let cheer = World.Gesture(kind: .cheer, fromRegion: .americas, at: "x")
        let plays = stride(from: Int64(0), through: 40 * 60_000, by: 10 * 60_000).map {
            g.arrived([cheer], quiet: false, at: $0).first?["plays"]?.bool != false
        }
        XCTAssertEqual(plays, [true, false, false, true, false])
    }

    func tick(_ world: WorldLink, _ at: Int64, on: Bool = true, quiet: Bool = false, me: WorldLink.Now = WorldTests.me) {
        queue.sync { world.tick(me, on: on, quiet: quiet, today: "2026-11-08", at: at) }
        settle()
    }

    func calls() -> [String] { Stub.seen.map { "\($0.method) \($0.path)" } }

    /// A 429 waits as long as it says, and the same send goes again then,
    /// its seq and counts as they were. A buddy the world forgot, by the
    /// server's own 401, joins again, after a wait.
    func testTooSoonWaitsAndAForgottenBuddyJoinsAgainLater() throws {
        let world = link()
        tick(world, 0)
        world.heard(Event(at: 0, source: .claude, type: .turn, phase: .end, specificType: "Stop", session: "s"), at: 0)
        Stub.answer = { method, _ in method == "PUT" ? (429, #"{"error":"too_soon"}"#) : (200, "{}") }
        tick(world, 1_000)
        let first = try XCTUnwrap(Stub.seen.last?.body)
        let tries = Stub.seen.count
        tick(world, 15_000)
        XCTAssertEqual(Stub.seen.count, tries, "Retry-After: 20")
        Stub.answer = { _, _ in (200, #"{"ok":true}"#) }
        tick(world, 22_000)
        let again = try XCTUnwrap(Stub.seen.last?.body)
        XCTAssertEqual(again["seq"] as? Int, first["seq"] as? Int, "the same seq")
        XCTAssertEqual((again["added"] as? [String: Int])?["turns"], 1)
        Stub.answer = { method, _ in method == "PUT" ? (401, #"{"error":"unauthorized"}"#) : (201, #"{"id":"b2","key":"k2","name":"Mochi"}"#) }
        tick(world, 22_000 + WorldLink.heartbeatMs)
        tick(world, 23_000 + WorldLink.heartbeatMs)
        XCTAssertNotEqual(calls().last, "POST /v1/buddies", "not at once")
        tick(world, 22_000 + WorldLink.heartbeatMs + WorldLink.backoffMs)
        XCTAssertEqual(calls().last, "POST /v1/buddies")
    }

    /// No rejoin storm: a 404, or a 401 that isn't the world server's own
    /// (a wrong URL, a deployment gone or protected), keeps the key and
    /// backs off; a join that fails backs off too.
    func testOnlyTheServersOwn401ForgetsTheKey() throws {
        let world = link()
        tick(world, 0)
        let key = dir.appendingPathComponent(WorldLink.fileName).path
        for (i, (status, body)) in [(404, #"{"error":"not_found"}"#), (401, "<html>Authentication Required</html>")].enumerated() {
            Stub.seen = []
            Stub.answer = { _, _ in (status, body) }
            let at = Int64(i + 1) * 100_000_000
            tick(world, at)
            tick(world, at + 1_000)
            XCTAssertEqual(calls(), ["PUT /v1/buddies/me"], "\(status): once, then it waits: \(calls())")
            XCTAssertTrue(FileManager.default.fileExists(atPath: key), "\(status): the key stays")
        }
        let fresh = WorldLink(client: client(),
                              stateDir: try newDir())
        Stub.seen = []
        Stub.answer = { _, _ in (404, "not here") }
        tick(fresh, 0)
        tick(fresh, 1_000)
        tick(fresh, 2_000)
        XCTAssertEqual(calls(), ["POST /v1/buddies"], "a failed join waits too")
    }

    func newDir() throws -> URL {
        let d = dir.appendingPathComponent(UUID().uuidString.prefix(6).description)
        try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    /// The key file is the owner's only from the start, never more open.
    func testTheKeyIsReadableOnlyByYou() throws {
        let world = link()
        tick(world, 0)
        let attributes = try FileManager.default.attributesOfItem(atPath: dir.appendingPathComponent(WorldLink.fileName).path)
        XCTAssertEqual((attributes[.posixPermissions] as? NSNumber)?.intValue, 0o600)
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.appendingPathComponent(WorldLink.fileName + ".new").path))
    }

    /// Gestures held for the morning outlive a quit.
    func testHeldGesturesOutliveAQuit() throws {
        let world = link()
        tick(world, 0)
        tick(world, 1_000, quiet: true)
        XCTAssertEqual(world.gestures.waiting.count, 1)
        let next = link()
        var events: [Event] = []
        next.onEvents = { events += $0 }
        tick(next, 2_000)
        XCTAssertEqual(events.first?["held"]?.bool, true)
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.appendingPathComponent(WorldLink.waitingFileName).path))
    }

    /// The screen locking sends "asleep" even with a send on its way: as
    /// soon as that one's answered. An unlock with the world off asks nothing.
    func testAsleepIsntDroppedAndTheUnlockFollowsTheSwitch() throws {
        let world = link()
        tick(world, 0)
        queue.sync {
            world.tick(Self.me, on: true, quiet: false, today: "2026-11-08", at: 1_000)
            world.sleep(Self.me, on: true, at: 1_000)
        }
        settle()
        tick(world, 2_000)
        XCTAssertEqual(Stub.seen.last?.body?["activity"] as? String, "asleep")
        Stub.seen = []
        queue.sync { world.checkGestures(on: false, quiet: false, at: 3_000) }
        settle()
        XCTAssertEqual(calls(), [])
    }

    /// The globe's edge is drawn over the air round it: along a line out
    /// from the middle, no pixel is darker than the air just past it.
    func testTheGlobesEdgeHasNoDarkLine() throws {
        let size = 200, frame = Globe.Frame(middle: CGPoint(x: 100, y: 100), radius: 60)
        let image = try XCTUnwrap(Globe.image(CGSize(width: size, height: size), scale: 1, frame: frame, eye: .init(0, 20), sun: .init(40, 10)))
        let bytes = [UInt8](try XCTUnwrap(image.dataProvider?.data) as Data)
        for degrees in 0..<360 {
            let a = Double(degrees) * .pi / 180
            func blue(_ r: Double) -> Int { Int(bytes[(Int(100 + r * sin(a)) * size + Int(100 + r * cos(a))) * 4 + 2]) }
            let air = blue(63)
            for r in [58.5, 59, 59.5, 60, 60.5, 61] { XCTAssertTrue(blue(r) >= air - 2, "\(degrees)° at \(r): \(blue(r)) under \(air)") }
        }
    }
}
