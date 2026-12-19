import XCTest
@testable import BoopKit

final class CrewNameTests: XCTestCase {
    private func names(_ title: String?, project: String = "Orbit") -> [String] {
        CrewName.candidates(title: title, project: project, client: "Codex")
    }

    func testDifferentTopicsAfterTheSamePrefix() {
        let prefix = "[Orbit] Review the next international marketplace release · "
        XCTAssertEqual(names(prefix + "Invoice for Canada").first, "Invoice")
        XCTAssertEqual(names(prefix + "Receipt for Canada").first, "Receipt")
        XCTAssertEqual(names("Fix Orbit login and checkout for mobile"), ["Login", "Checkout", "Mobile"])
        XCTAssertEqual(names("Build API and api"), ["API"])
        XCTAssertEqual(names("Review UI"), ["UI"])
    }

    func testKeepsFrontAndBackEndTogether() {
        XCTAssertEqual(names("[Orbit] Review the front end"), ["Front end"])
        XCTAssertEqual(names("Build Orbit FRONT-END and back end"), ["Front end", "Back end"])
        XCTAssertEqual(names("front-end"), ["Front end"])
        XCTAssertEqual(names("Fix back-end login").first, "Login")
        XCTAssertEqual(names("Orbit review end"), ["End"])
        XCTAssertEqual(CrewName.numbered("Front end", 2), "Frontend 2")
        XCTAssertEqual(CrewName.repairedEnd("End 2", title: "Review back-end"), "Back end")
        XCTAssertEqual(CrewName.repairedEnd("End", title: "Year end"), "End")
    }

    func testCompactTitlesAndFallbacks() {
        XCTAssertEqual(names("PDF export").first, "PDF export")
        XCTAssertEqual(names("云仓成本").first, "云仓成本")
        XCTAssertEqual(names("日本語の表示と翻訳チェック").contains("翻訳"), true)
        XCTAssertEqual(names("결제 검토").first, "결제")
        XCTAssertEqual(names(nil), ["Orbit"])
        XCTAssertEqual(names("☁️", project: ""), ["Codex"])
        XCTAssertEqual(CrewName.candidates(title: nil, project: "", client: ""), ["Chat"])
    }

    func testLabelsKeepComposedTextWithinTheDeskWidth() {
        XCTAssertEqual(CrewName.clean("\tCafe\u{301}\n\u{202e}  Q3 🐙"), "Café Q3")
        XCTAssertEqual(CrewName.clean("東京大阪京都"), "東京大阪京")
        XCTAssertEqual(CrewName.clean("123456789ｶﾞ"), "123456789")
        XCTAssertEqual(CrewName.clean("12345678ｶﾞ"), "12345678ｶﾞ")
        XCTAssertNil(CrewName.clean(" \u{2066}\u{0} \n…"))
        XCTAssertNil(CrewName.clean("🐙"))
    }

    func testNumberingLeavesTheSuffixVisible() {
        XCTAssertEqual(CrewName.numbered("Deployment", 2), "Deployme 2")
        XCTAssertEqual(CrewName.numbered("배송비비교", 14), "배송비 14")
        for n in [2, 12, 300, Int.max] {
            let label = CrewName.numbered("１２３４５", n)
            XCTAssertEqual(CrewName.clean(label), label)
            XCTAssertLessThanOrEqual(StateSnapshot.width(label), 10)
        }
    }
}
