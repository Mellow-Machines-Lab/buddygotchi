/// What a line is for: the answer to the purpose question
/// (`Decision.purpose`), and a recording's label. The tone isn't here: the
/// face gives it.
public enum Purpose: String, Codable, CaseIterable, Sendable {
    // Most of the time.
    case cheer, relief, brag, report, complain, comfort, thanks, tease, surprise
    // When you come or go, when Boop or an agent wants something, and
    // when Boop sees something.
    case greet, ask, notice
    // When you talk to Boop.
    case yes, no, unsure

    /// Whether another purpose can't stand in for it. A search by meaning
    /// mixes "yes" up with "no", so these are never near enough.
    public var strict: Bool {
        switch self {
        case .greet, .ask, .notice, .yes, .no, .unsure: true
        case .cheer, .relief, .brag, .report, .complain, .comfort, .thanks, .tease, .surprise: false
        }
    }

    /// As the question offers it.
    var what: String {
        switch self {
        case .cheer: "Celebrate it."
        case .relief: "Breathe out: it's over, or it's better."
        case .brag: "Be proud of it, a little smug."
        case .report: "Say plainly what happened."
        case .complain: "Grumble about it, on the person's side."
        case .comfort: "Be kind about it."
        case .thanks: "Thank the person."
        case .tease: "Joke about it."
        case .surprise: "Not have seen it coming."
        case .greet: "Say hello or goodbye."
        case .ask: "Ask the person for something."
        case .notice: "Point out what it sees."
        case .yes: "Agree."
        case .no: "Not agree."
        case .unsure: "Not know, or not have understood."
        }
    }
}

/// How long a line is, the shortest first.
public enum Length: Int, CaseIterable, Comparable, Sendable {
    case sound, short, long

    public var name: String { "\(self)" }
    init?(name: String) {
        guard let it = Self.allCases.first(where: { $0.name == name }) else { return nil }
        self = it
    }

    /// As the question offers it.
    var what: String {
        switch self {
        case .sound: "A sound, with no words."
        case .short: "A word or two."
        case .long: "A short sentence."
        }
    }

    public static func < (a: Length, b: Length) -> Bool { a.rawValue < b.rawValue }
}

/// What a line names, where it names something. Code reads a moment's
/// subject from what happened; a model is never asked.
public enum Subject: String, Codable, CaseIterable, Sendable {
    /// The checks and releases Boop knows.
    case tests, build, ship
    /// A report, a page, a picture, a pull request.
    case result
    /// What an agent hands you to look at or answer.
    case plan, question
    /// What Boop notices around you.
    case mail, meeting, weather, app
}

/// Something that is true at a moment. A recording says which of these it
/// needs before Boop may say it, so a line is never untrue.
public enum Fact: String, Codable, CaseIterable, Sendable {
    // A turn.
    case finished, finishedLong = "finished_long", finishedHard = "finished_hard"
    /// A win short of the gold rush, which a little win's words fit.
    case finishedLittle = "finished_little"
    case failed, failedLong = "failed_long", failedAgain = "failed_again", gaveUp = "gave_up"
    case checkFailed = "check_failed", fixed, fixedHard = "fixed_hard", shipped
    // You at the Mac.
    case youBack = "you_back", awayShort = "away_short", awayHour = "away_hour", awayDays = "away_days"
    /// Back on the same day: Boop has not slept since.
    case sameDay = "same_day"
    /// At night means good night, which may come in the evening too.
    case youLeave = "you_leave", night, evening
    // An agent that waits, and your answer to it.
    case waits, waitsApproval = "waits_approval", waitsQuestion = "waits_question", waitsPlan = "waits_plan", pointing, patient
    case answered, answeredQuick = "answered_quick", answeredApproval = "answered_approval"
    case answeredQuestion = "answered_question", answeredPlan = "answered_plan"
    // Your hand.
    case poked, pokedAgain = "poked_again", pokedLots = "poked_lots", tickled, tickledLots = "tickled_lots", pokedPlay = "poked_play", ruffled, lifted, woken, wantsPet = "wants_pet", highFive = "high_five", soothed
    case stillCross = "still_cross", stillSad = "still_sad", madeUpCross = "made_up_cross", madeUpSad = "made_up_sad"
    case yourDoing = "your_doing", firstTime = "first_time", byTouch = "by_touch", byWords = "by_words"
    // Your words.
    case youSpoke = "you_spoke", greeted, saidHi = "said_hi", praised, loved, sorry, luck, goodNews = "good_news", personSad = "person_sad"
    /// Worn out, where a word to slow down fits, which it never does a
    /// loss, and cross with the work, where Boop grumbles along.
    case personWorn = "person_worn", personFedUp = "person_fed_up"
    case playful, joked, rude, misheard, asked, askedYesNo = "asked_yes_no", askedStatus = "asked_status", agentsWork = "agents_work", hushed
    case thanked, youTold = "you_told", requested
    // Boop itself: a low mood, a soul that swears, a soul that talks
    // back, and a title it calls you by.
    case boopLow = "boop_low", swears, sassy, titled
    // A line that comes with its sign, by name: never searched for.
    case noticed
    case remarkRun = "remark_run", remarkFast = "remark_fast", remarkSlow = "remark_slow", remarkFive = "remark_five", remarkTen = "remark_ten"
    case remarkBest = "remark_best", remarkFirst = "remark_first", remarkLateOne = "remark_late_one", remarkEarly = "remark_early"
    case remarkLate = "remark_late"
    /// A sound that goes with a line the writer wrote, which the sign
    /// shows: by its face, bright, cross or neither (`NearestRecording`).
    case writtenBright = "written_bright", writtenSoft = "written_soft", writtenCross = "written_cross"
    /// Never true: a line recorded once that Boop no longer says.
    case retired

    /// The facts that say what happened, in words, which the search by
    /// meaning compares with a recording's `say_when`. The first that's
    /// true opens the sentence; the rest add to it.
    static let told: [(Fact, String)] = [
        (.finished, "A task finished."), (.finishedLong, "It took a long time."), (.finishedHard, "Checks failed on the way, and it was hard."),
        (.fixed, "A check that failed passes again."), (.fixedHard, "It failed many times before."), (.shipped, "The work went out: it is released."),
        (.failed, "Something failed."), (.failedLong, "It was a long task."), (.failedAgain, "The same thing failed again."),
        (.gaveUp, "An agent is stuck and gave up."), (.checkFailed, "A check failed."),
        (.youBack, "The person came back to the desk."), (.awayShort, "It was a very short break."), (.awayHour, "They were away for hours."),
        (.awayDays, "They were away for days."), (.youLeave, "The person leaves the desk."), (.night, "It is late at night."),
        (.waits, "An agent waits for the person."), (.answered, "The person answered an agent."), (.answeredQuick, "They were very quick."),
        (.answeredApproval, "They let it go ahead."), (.answeredQuestion, "It was a question."), (.answeredPlan, "It was a plan."),
        (.poked, "Someone pokes Boop, once and friendly."), (.pokedAgain, "Someone keeps poking or shaking Boop."),
        (.pokedLots, "Someone does not stop poking or shaking Boop."), (.tickled, "Someone tickles Boop."),
        (.tickledLots, "Someone does not stop tickling Boop, and it laughs."), (.pokedPlay, "Someone keeps poking Boop, who only pretends to be hurt."), (.ruffled, "Someone strokes Boop the wrong way, to tease it."),
        (.lifted, "The person picks Boop up."), (.woken, "A touch wakes Boop up."),
        (.wantsPet, "Boop wants a pet."), (.highFive, "The person gave Boop a high five."), (.soothed, "The person stroked Boop."),
        (.stillCross, "Boop is still cross."), (.stillSad, "Boop is still sad."), (.madeUpCross, "Boop is no longer cross."), (.madeUpSad, "Boop is no longer sad."),
        (.greeted, "The person says hello."), (.saidHi, "They say hi."), (.praised, "The person is kind to Boop."), (.loved, "They love Boop."), (.sorry, "They are sorry."),
        (.thanked, "The person thanks Boop."), (.youTold, "The person tells Boop something."),
        (.requested, "The person wants Boop to do something."), (.luck, "The person hopes for luck."), (.goodNews, "The person has good news."), (.personSad, "The person is sad."), (.personWorn, "They are tired."), (.personFedUp, "The person is cross with their work."),
        (.joked, "The person tells a joke."), (.rude, "The person is mean to Boop."), (.misheard, "Boop did not understand."),
        (.asked, "The person asked something Boop does not know."), (.askedYesNo, "The answer is yes or no."), (.askedStatus, "The person asks how the agents are doing."),
        (.agentsWork, "The agents still work."), (.hushed, "The person asks Boop to be quiet."), (.boopLow, "Boop is sad or cross."),
    ]

    /// What the facts say happened.
    static func happened(_ facts: Set<Fact>) -> String {
        told.filter { facts.contains($0.0) }.map(\.1).joined(separator: " ")
    }
}
