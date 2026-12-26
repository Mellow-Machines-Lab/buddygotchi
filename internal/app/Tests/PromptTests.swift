import Foundation
import MellowHarness
import XCTest
@testable import BoopKit

/// Your prompt, read on the Mac (`PromptIntake`): scrubbed of secrets,
/// counted, labelled, and only its reading logged and heard by the brain.
final class PromptTests: XCTestCase {
    /// Every secret shape becomes `[secret]`, keeping the name it was given;
    /// ordinary words, paths and numbers stay.
    func testTheScrubberTakesSecretsOut() {
        let cases: [(String, String)] = [
            ("use sk-proj-8f2aQz91kLmN0pQrStUv to call it", "use [secret] to call it"),
            ("token ghp_abcdefghijklmnopqrstuvwxyz0123456789", "token [secret]"),
            ("aws AKIAIOSFODNN7EXAMPLE here", "aws [secret] here"),
            ("slack xoxb-1234567890-abcdefghij", "slack [secret]"),
            ("set API_KEY=abc123def456 and go", "set API_KEY=[secret] and go"),
            ("password: hunter2!", "password: [secret]"),
            (#"{"token": "abc.def"}"#, #"{"token": [secret]}"#),
            ("open https://me:pa55word@example.com/x", "open https://[secret]@example.com/x"),
            ("GET /cb?code=1&access_token=zzz&x=2", "GET /cb?code=1&access_token=[secret]&x=2"),
            ("jwt eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxIn0.c2lnbmF0dXJl ok", "jwt [secret] ok"),
            ("mail jo.smith+boop@example.co.uk now", "mail [secret] now"),
            ("hash 3f786850e387550fdab836ed7e6dc881de23001b done", "hash [secret] done"),
            ("-----BEGIN RSA PRIVATE KEY-----\nMIIEow\n-----END RSA PRIVATE KEY-----", "[secret]"),
        ]
        for (text, scrubbed) in cases { XCTAssertEqual(Scrubber.scrub(text), scrubbed, text) }
        let plain = "fix src/components/UploadButton.tsx: the 413 at 5MB, then run npm test (v1.4.0)"
        XCTAssertEqual(Scrubber.scrub(plain), plain, "paths, numbers and versions stay")
    }

    /// The scrubber against two corpora: every made-up secret in its real
    /// format is gone (`must-scrub.tsv`: the text, a tab, the secret), and
    /// ordinary prompt text, paths, versions, SQL, UUIDs and short hashes
    /// come through untouched (`must-keep.txt`).
    func testTheScrubbersCorpora() throws {
        let dir = CharacterPackTests.repo.appendingPathComponent("internal/app/Tests/Fixtures/scrubber")
        func lines(_ file: String) throws -> [String] {
            try String(contentsOf: dir.appendingPathComponent(file), encoding: .utf8).split(separator: "\n").map(String.init)
                .filter { !$0.hasPrefix("#") }
        }
        let secrets = try lines("must-scrub.tsv")
        XCTAssertGreaterThanOrEqual(secrets.count, 18)
        for line in secrets {
            let parts = line.split(separator: "\t").map(String.init)
            let text = parts[0].replacingOccurrences(of: "\\n", with: "\n"), scrubbed = Scrubber.scrub(text)
            XCTAssertFalse(scrubbed.contains(parts[1]), "kept a secret: \(scrubbed)")
            XCTAssertTrue(scrubbed.contains(Scrubber.secret), scrubbed)
        }
        for line in try lines("must-keep.txt") { XCTAssertEqual(Scrubber.scrub(line), line) }
    }

    /// Pins `PromptReading.Length.bounds`: a few words under 25 characters,
    /// a sentence under 150, a paragraph under 600, an essay beyond.
    func testTheLengthBands() {
        for (n, length) in [(24, PromptReading.Length.words), (25, .sentence), (149, .sentence), (150, .paragraph),
                            (599, .paragraph), (600, .essay)] {
            XCTAssertEqual(PromptReading.Length(String(repeating: "a", count: n)), length, "\(n)")
        }
        XCTAssertEqual(PromptReading.Length("   continue \n"), .words, "the spaces around it don't count")
    }

    /// Counted with no model: the buddies' names said as words, in any
    /// case, and the tone the words plainly show; capitals are shouting.
    func testCountingSeesTheNameAndThePlainTone() {
        func read(_ text: String) -> PromptReading { PromptReading(counting: text, names: ["Pip", "Bo"]) }
        XCTAssertEqual(read("ok pip, watch this").named, ["Pip"], "the name as the buddy's called")
        XCTAssertEqual(read("pipe the logs to a file").named, [], "a word, not part of one")
        XCTAssertEqual(read("bo and PIP, both of you").named, ["Pip", "Bo"])
        // Two buddies of one pack are called by their pack and place.
        let twins = { PromptReading(counting: $0, names: ["Boop Left", "Boop Right"]).named }
        XCTAssertEqual(twins("boop left, look at this"), ["Boop Left"], "a name of two words, as words")
        XCTAssertEqual(twins("the boop on the left"), [], "its words, but not together")
        XCTAssertEqual(twins("BOOP RIGHT and boop left"), ["Boop Left", "Boop Right"])
        XCTAssertEqual(read("WHY IS THE LOGIN STILL BROKEN").tone, .shouting)
        XCTAssertNil(read("fix the API").tone, "a capitalised word isn't shouting")
        XCTAssertEqual(read("please add a retry").tone, .polite)
        XCTAssertEqual(read("Thanks so much, add a retry").phrases, ["Thanks"], "the cue is a phrase, as you spelled it")
        XCTAssertEqual(read("WHY IS THE LOGIN STILL BROKEN").phrases, [], "shouting has no cue word")
        XCTAssertEqual(read("ultrathink: why is it stale").tone, .careful)
        for words in ["just quickly fix it", "it's urgent", "the importer is down in production!!!"] { XCTAssertEqual(read(words).tone, .rushed, words) }
        XCTAssertNil(read("the count is down to two").tone)
        XCTAssertEqual(read("fix this right now").tone, .rushed)
        for words in ["what model are we using right now", "looks fine. how does auth work right now?", "is it live right now"] {
            XCTAssertNil(read(words).tone, "\(words): at present, no hurry")
        }
        XCTAssertEqual(read("thanks for breaking the build again").tone, .frustrated, "no thanks at all")
        XCTAssertEqual(read("ok it's Still Broken").phrases, ["Still Broken"])
        XCTAssertEqual(read("fucking css").phrases, [], "a strong swear is heard, never held up")
        XCTAssertEqual(read("lol ok try again 🙃").tone, .playful)
        XCTAssertNil(read("fix the login redirect").tone)
        XCTAssertNil(read("fix the login redirect").kind, "the kind needs labels")
    }

    /// Given phrases are kept only if they really are in the prompt,
    /// fit a sign and hold no secret, at most three; its shouting is
    /// dropped, and a counted tone stands over its calm.
    func testALabelIsCheckedAgainstThePrompt() {
        let text = Scrubber.scrub("it's Still Broken again, key sk-proj-8f2aQz91kLmN0pQrStUv, please fix")
        var reading = PromptReading(counting: text, names: [])
        reading.label(.init(kind: .fix, tone: .calm, phrases: ["still broken", "ensure stability", "[secret]", "it's Still Broken again, key",
                                                              "again", "please", "fix"]), in: text)
        XCTAssertEqual(reading.kind, .fix)
        XCTAssertEqual(reading.phrases, ["Still Broken", "again", "please"], "its own spelling, three at most")
        XCTAssertEqual(reading.tone, .frustrated, "the counted tone over the labels' calm")
        reading.label(.init(tone: .polite), in: text)
        XCTAssertEqual(reading.tone, .polite, "more than calm wins over a counted cue")
        var plain = PromptReading(counting: "ship it to prod", names: [])
        plain.label(.init(kind: .deploy, tone: .shouting), in: "ship it to prod")
        XCTAssertNil(plain.tone, "shouting is counted, never heard")
    }

    /// The counted cue is a phrase only while its tone is the reading's:
    /// a "please" under a frustrated tone given would put
    /// "please :(" on a sign.
    func testACueStaysOnlyWithItsTone() {
        let text = "please, the login is broken"
        func labelled(_ labels: PromptReading.Labels) -> PromptReading {
            var reading = PromptReading(counting: text, names: [])
            XCTAssertEqual(reading.phrases, ["please"])
            reading.label(labels, in: text)
            return reading
        }
        let frustrated = labelled(.init(tone: .frustrated, phrases: ["is broken"]))
        XCTAssertEqual(frustrated.tone, .frustrated)
        XCTAssertEqual(frustrated.phrases, ["is broken"], "the given tone won: no cue")
        XCTAssertEqual(labelled(.init(tone: .polite, phrases: ["is broken"])).phrases, ["is broken", "please"], "the same tone")
        XCTAssertEqual(labelled(.init(tone: .calm)).phrases, ["please"], "the counted tone stands over calm, and its cue")
        XCTAssertEqual(labelled(.init()).phrases, ["please"])
    }

    /// A phrase is kept as the board's sign font draws it
    /// (`Signs.drawn`): an accent typed as its own mark joins its letter,
    /// curly quotes and dashes go plain, and a phrase with anything else
    /// the board would draw as "?" is dropped, the cue's included.
    func testPhrasesAreWhatTheBoardDraws() {
        XCTAssertEqual(Signs.drawn("“so” — it’s fine…"), "\"so\" - it's fine...")
        XCTAssertEqual(Signs.drawn("cafe\u{301} · déjà vu"), "café · déjà vu")
        XCTAssertEqual(Signs.drawn("cafe\u{301}")?.utf8.count, 5, "é precomposed, which the board folds to e, not e and a ?")
        XCTAssertEqual(Signs.drawn("还是不行"), "还是不行")
        XCTAssertNil(Signs.drawn("ok 🙃"))
        XCTAssertNil(Signs.drawn("q\u{301}"), "a mark with no letter to join")
        func read(_ text: String, _ phrases: [String]) -> [String] {
            var reading = PromptReading(counting: text, names: [])
            reading.label(.init(tone: .frustrated, phrases: phrases), in: text)
            return reading.phrases
        }
        XCTAssertEqual(read("登录还是不行, still broken", ["登录还是不行", "still broken"]), ["登录还是不行", "still broken"])
        XCTAssertEqual(read("it’s broken on mobile", ["it’s broken"]), ["it's broken"], "a curly apostrophe")
        XCTAssertEqual(read("the cafe\u{301} page is broken", ["café page"]).map(\.utf8.count), [10], "a decomposed accent, precomposed")
        XCTAssertEqual(PromptReading(counting: "🙃 try again", names: []).tone, .playful)
        XCTAssertEqual(PromptReading(counting: "🙃 try again", names: []).phrases, [], "a cue the board can't draw is no phrase")
    }

    /// The reading round-trips through an event's facts, and the labels'
    /// three lines parse, anything off a list dropped.
    func testTheReadingAsFactsAndTheLabels() {
        let reading = PromptReading(length: .sentence, named: ["Pip"], kind: .cleanup, tone: .playful, phrases: ["bye bye"])
        XCTAssertEqual(PromptReading(facts: reading.facts), reading)
        XCTAssertEqual(reading.facts["named"], .array(["Pip"]), "which names, as the buddies are called")
        XCTAssertNil(PromptReading(facts: ["kind": "fix"]), "not a reading without its length")
    }

    /// Counted with no model, a message's stock lines and apologies are
    /// its tone, with the cue as a phrase, and what it plainly claims its
    /// kind: that it couldn't finish before that it's done, and a question
    /// only when it ends with one. The rest needs labels.
    func testCountingAMessageCatchesItsStockLinesAndClaims() {
        func read(_ text: String) -> MessageReading { MessageReading(counting: text) }
        let stock = read("You're absolutely right! I'll fix that.")
        XCTAssertEqual(stock.tone, .fawning)
        XCTAssertEqual(stock.phrases, ["absolutely right"])
        XCTAssertNil(stock.kind, "a promise claims nothing")
        XCTAssertEqual(read("Good catch, the check was missing.").tone, .fawning)
        let sorry = read("I apologize for the confusion. It works now.")
        XCTAssertEqual(sorry.kind, .done)
        XCTAssertEqual(sorry.tone, .apologetic)
        XCTAssertEqual(sorry.phrases, ["I apologize"])
        XCTAssertEqual(read("Sorry, my last change broke the build. It compiles again.").tone, .apologetic)
        XCTAssertEqual(read("Sorry, my last change broke the build. It compiles again.").phrases, ["Sorry"], "the cue, with no mark")
        XCTAssertEqual(read("My apologies: the import is fixed now.").tone, .apologetic)
        for said in ["Sorry I missed that, it's in now.", "Sorry \u{2014} I broke the build; it compiles again.",
                     "Apologies, the build was mine. Fixed.", "I\u{2019}m sorry, that was my change.", "I apologise for the noise."] {
            XCTAssertEqual(read(said).tone, .apologetic, said)
        }
        let mentioned = read("Still open: apologies don't soften a grumpy Boop, and the sorry state of eval 38.")
        XCTAssertNil(mentioned.tone, "a message that only mentions apologies isn't one")
        XCTAssertNil(mentioned.kind, "a list of what's open claims nothing")
        XCTAssertEqual(read("All done! Everything is working great now.").kind, .done)
        XCTAssertEqual(read("Done: the fix is in and all the tests pass.").kind, .done)
        XCTAssertEqual(read("I couldn't get the build to work, though the unit tests pass.").kind, .partly, "some of it works: half done, not given up")
        XCTAssertEqual(read("I couldn't get the build to work. The unit test for it is written.").kind, .stuck, "couldn't, before done")
        XCTAssertEqual(read("Before I start: should the export return JSON or CSV? ").kind, .question)
        let next = read("I added the export and all the tests pass. Want me to open a PR?")
        XCTAssertEqual(next.kind, .done, "work done, and a question after it")
        XCTAssertTrue(next.asks)
        XCTAssertEqual(MessageReading(facts: next.facts), next)
        XCTAssertEqual(read("I fixed the layout, but the login test still fails.").kind, .partly)
        XCTAssertEqual(read("Why? The cache was stale, so I cleared it.").kind, .other, "a question inside isn't one")
        XCTAssertEqual(read("Renamed getUser to fetchUser in 4 files.").kind, .other, "it did something, and says no more")
        for job in ["Migration applied in production in 48s. No lock contention.", "40 branches deleted.", "Ran on production: 5,210 updated, 0 errors.", "Sent. It reads as delivered."] {
            XCTAssertEqual(read(job).kind, .other, job)
        }
        for answer in ["The export has two columns.", "The config was changed on Tuesday.", "No files changed.", "p95 on search is 640 ms."] {
            XCTAssertNil(read(answer).kind, answer)
        }
        XCTAssertNil(read("Renamed getUser to fetchUser in 4 files.").tone)
        XCTAssertNil(read("ALL DONE, EVERYTHING WORKS NOW").tone, "a message has no shouting")
    }

    /// A message's label is checked against it as a prompt's is: its kind
    /// over the counted one, which stays when it has none; the counted
    /// stock line over its calm; only the phrases really in it.
    func testAMessagesLabelIsCheckedAgainstIt() {
        let text = "You're absolutely right! I'll fix that."
        var reading = MessageReading(counting: text)
        reading.label(.init(kind: .answer, tone: .calm, phrases: ["absolutely right", "made up", "fix that"]), in: text)
        XCTAssertEqual(reading.kind, .answer)
        XCTAssertEqual(reading.tone, .fawning, "the counted stock line stands over the labels' calm")
        XCTAssertEqual(reading.phrases, ["absolutely right", "fix that"])
        var done = MessageReading(counting: "All done: the tests pass.")
        done.label(.init(tone: .upbeat), in: "All done: the tests pass.")
        XCTAssertEqual(done.kind, .done, "labels with no kind keeps the counted one")
        XCTAssertEqual(done.tone, .upbeat)
    }

    /// Pins the finish's line: what the message's reading says goes after
    /// what the turn did, in the message's place, and its words go under
    /// it; a reading that says nothing leaves the line as it was.
    func testAFinishSaysWhatItsMessageSaid() {
        let finish = #"claude finished turn 4 on "api": done, a short turn, 1 tool call."#
        XCTAssertEqual(EventLine.finished(finish, saying: MessageReading(length: .sentence, kind: .done, tone: .apologetic)),
                       #"claude finished turn 4 on "api": done, a short turn, 1 tool call, saying it's done, apologetic."#)
        XCTAssertEqual(EventLine.finished(finish, saying: MessageReading(length: .words, kind: .other, tone: .fawning)),
                       #"claude finished turn 4 on "api": done, a short turn, 1 tool call, fawning."#)
        XCTAssertEqual(EventLine.finished(finish, saying: MessageReading(length: .words, kind: .question)),
                       #"claude finished turn 4 on "api": done, a short turn, 1 tool call, asking you something."#)
        XCTAssertEqual(EventLine.finished(finish, saying: MessageReading(length: .words, tone: .calm)), finish)
        XCTAssertEqual(EventLine.finished(finish, saying: MessageReading(length: .words, kind: .done, asks: true)),
                       #"claude finished turn 4 on "api": done, a short turn, 1 tool call, saying it's done, asking you something."#)
        XCTAssertEqual(EventLine.itsWords(["absolutely right"]), #"Its words: "absolutely right"."#)
        XCTAssertNil(EventLine.itsWords([]))
    }

    /// The agent's last message leaves the turn end, which waits with no
    /// line of its own, so HISTORY has the finish once: its reading's line
    /// is the finish, saying what the message said, and wakes the brain. Neither the transcript, the line nor the brain's
    /// prompt holds a word of it but "Its words". A finish with no message
    /// wakes it as ever.
    func testOnlyTheMessagesReadingReachesTheBrain() throws {
        let rig = CoreRig()
        rig.send(.turnStart)
        rig.wait(20_000)
        let message = "PRIVATE_CLOSING_5001 You're absolutely right! I'll fix that with sk-proj-8f2aQz91kLmN0pQrStUv."
        let fx = rig.send(.turnEnd, message: message)
        let lines = rig.pipeline.transcript.events.map(\.jsonLine).joined()
        for word in ["PRIVATE_CLOSING", "fix that", "sk-proj"] { XCTAssertFalse(lines.contains(word), "no \(word) in the transcript") }
        XCTAssertEqual(woke(fx), [#"claude finished turn 1 on "landing": done, a short turn, no tool calls, fawning."#])
        XCTAssertEqual(events(fx).map(\.name), ["last_message"], "the turn end shows no line of its own")
        XCTAssertEqual(events(fx).last?.notes, [#"Its words: "absolutely right"."#])
        XCTAssertEqual(finished(fx), ["done"])
        let end = try XCTUnwrap(rig.pipeline.transcript.events.first { $0.kind == "turn_end" })
        XCTAssertEqual(end[PromptIntake.readingFollows], .bool(true))
        let read = try XCTUnwrap(rig.pipeline.transcript.events.last)
        let state = rig.pipeline.harness.prompt(for: read)
        XCTAssertTrue(state.contains("NOW (") && state.contains("fawning.\n  Its words: \"absolutely right\"."), state)
        for word in ["PRIVATE_CLOSING", "fix that", "sk-proj"] { XCTAssertFalse(state.contains(word), "no \(word) in the brain's prompt") }
        rig.wait(5000)
        rig.send(.turnStart)
        rig.wait(5000)
        XCTAssertEqual(woke(rig.send(.turnEnd)), [#"claude finished turn 2 on "landing": done, a very short turn, no tool calls."#], "chat: no quick win")
    }

    /// A finish whose reading never came, the app having quit between the
    /// two, is still heard, once: its plain line under the next turn's
    /// start. One that has its reading says it in the finish's line.
    func testAFinishIsHeardOnceWithItsReadingOrWithout() throws {
        let rig = CoreRig()
        rig.send(.turnStart)
        rig.wait(20_000)
        func finish() throws -> (end: Event, text: PromptIntake.Text) {
            let (event, text) = PromptIntake.split(rig.event(.turnEnd, message: "All done: the tests pass."))
            let step = rig.pipeline.agent(event)
            XCTAssertEqual(step.views.map(\.wakesBrain), [], "the finish waits for its reading, with no line")
            return (try XCTUnwrap(step.recorded.first), try XCTUnwrap(text))
        }
        let unread = try finish()
        rig.wait(1000)
        XCTAssertEqual(lined(rig.send(.turnStart)), [#"claude started turn 2 on "landing"."#])
        let plain = #"claude finished turn 1 on "landing": done, a short turn, no tool calls."#
        XCTAssertNil(rig.pipeline.harness.line(unread.end.seq), "the finish waited with no line")
        let start = try XCTUnwrap(rig.pipeline.transcript.events.last { $0.kind == "turn_start" })
        XCTAssertEqual(rig.pipeline.harness.prompt(for: start).components(separatedBy: "\n").filter { $0.contains("finished turn 1") },
                       ["  " + plain], "the next pass hears the finish once, under the start")
        rig.wait(20_000)
        let read = try finish()
        rig.wait(1000)
        let step = rig.pipeline.read(PromptIntake.heard(read.text, names: []), about: read.end, at: rig.now)
        XCTAssertEqual(step.views.map(\.line), [#"claude finished turn 2 on "landing": done, a short turn, no tool calls, saying it's done."#], "chat: no quick win")
        XCTAssertEqual(step.views.map(\.wakesBrain), [true])
    }

    /// The prompt leaves the turn start, which says its reading follows
    /// and so doesn't wake the brain; the reading does, and the brain reads it,
    /// never the words but "Your words". A turn start with no prompt has
    /// its line and no pass.
    func testOnlyTheReadingReachesTheBrain() {
        let rig = CoreRig()
        let fx = rig.send(.turnStart, prompt: "the login is broken, please fix it")
        XCTAssertFalse(rig.pipeline.transcript.events.contains { $0["prompt"] != nil }, "no prompt in the transcript")
        XCTAssertEqual(woke(fx), [#"You asked claude on "landing" in a sentence, politely."#])
        let start = rig.pipeline.transcript.events.first { $0.kind == "turn_start" }
        XCTAssertEqual(start?[PromptIntake.readingFollows], .bool(true))
        rig.send(.turnEnd)
        rig.wait(5000)
        let bare = rig.send(.turnStart)
        XCTAssertEqual(lined(bare), [#"claude started turn 2 on "landing"."#])
        XCTAssertEqual(woke(bare), [], "no prompt: nothing wakes it")
        XCTAssertEqual(EventLine.asked(PromptReading(length: .essay, named: ["Pip"], kind: .fix, tone: .frustrated), agent: "codex",
                                       thread: #""api""#),
                       #"You asked codex on "api" for a fix, at length, frustrated, and said Pip's name."#)
        XCTAssertEqual(EventLine.asked(PromptReading(length: .words, named: ["Pip", "Bo"]), agent: "codex", thread: nil),
                       "You asked codex in a few words, and said Pip's and Bo's names.")
        XCTAssertEqual(EventLine.yourWords(["still broken", "please"]), #"Your words: "still broken", "please"."#)
        XCTAssertNil(EventLine.yourWords([]))
    }

    /// The intake reads a prompt as a prompt, with the labels given with it
    /// and its secrets out, and a message by its own lists.
    func testTheIntakeReadsEachTextAsItsOwn() {
        func heard(_ text: PromptIntake.Text, _ labels: PromptIntake.Labels? = nil) -> String {
            let h = PromptIntake.heard(text, names: ["Pip"], labels: labels)
            let list = { (key: String) in h.facts[key]?.array?.compactMap(\.string) ?? [] }
            return "\(h.kind.rawValue) \(h.facts["length"]?.string ?? "") \(h.facts["kind"]?.string ?? "-") \(list("named")) \(list("phrases"))"
        }
        XCTAssertEqual(heard(.prompt("hey pip")), #"prompt words - ["Pip"] []"#)
        let key = "sk-proj-8f2aQz91kLmN0pQrStUv"
        XCTAssertEqual(heard(.prompt("still broken, key \(key)"), .prompt(.init(kind: .fix, tone: .frustrated, phrases: ["still broken", key]))),
                       #"prompt sentence fix [] ["still broken"]"#, "a secret is no phrase")
        XCTAssertEqual(heard(.message("Pip, I'm stuck: \(key) is still broken"), .message(.init(kind: .stuck, phrases: ["still broken"]))),
                       #"last_message sentence stuck [] ["still broken"]"#, "no names: the agent's words aren't yours")
    }

    /// The intake takes a turn end's last message, and only one with words
    /// in it, and leaves a turn end without one as it is.
    func testTheIntakeSplitsAFinishsMessage() {
        let rig = CoreRig()
        let (end, text) = PromptIntake.split(rig.event(.turnEnd, message: "All green now."))
        XCTAssertEqual(text, .message("All green now."))
        XCTAssertNil(end["message"])
        XCTAssertEqual(end[PromptIntake.readingFollows], .bool(true))
        let (blank, none) = PromptIntake.split(rig.event(.turnEnd, message: " \n"))
        XCTAssertNil(none)
        XCTAssertNil(blank["message"], "a blank message isn't kept either")
        XCTAssertNil(blank[PromptIntake.readingFollows])
        XCTAssertNil(PromptIntake.split(rig.event(.turnEnd)).1)
    }
}
