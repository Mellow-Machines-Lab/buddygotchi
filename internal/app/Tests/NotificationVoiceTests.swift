import XCTest
@testable import BoopKit

final class NotificationVoiceTests: XCTestCase {
    func testBothOptInsAreRequiredForExplicitMail() throws {
        var rotation = Voice.NotificationRotation(seed: 42)
        for swearing in [false, true] {
            for explicit in [false, true] {
                for kind in ["mail", "meeting", "reminder", "invitation", "cancelled", "briefing"] {
                    let line = try XCTUnwrap(rotation.pick(kind, title: .majesty, frequency: .always,
                                                          swearing: swearing, explicitMail: explicit))
                    let strong = swearing && explicit && kind == "mail"
                    XCTAssertEqual(line.explicit, strong)
                    XCTAssertEqual(line.id == "notice.mail.explicit__excited", strong)
                    XCTAssertTrue(line.id.hasPrefix("notice." + kind + "."))
                    XCTAssertEqual(line.id.contains(".majesty__"), !strong)
                }
            }
        }
        XCTAssertNil(rotation.pick("subject", title: .majesty, frequency: .always, swearing: true, explicitMail: true))
    }

    func testMailTitleFollowsAddressAndRotates() throws {
        var rotation = Voice.NotificationRotation(seed: 31)
        func next(_ title: AddressTitle?) throws -> String {
            try XCTUnwrap(rotation.pick("mail", title: title, frequency: .sometimes, swearing: false,
                                        explicitMail: false)).id
        }
        var named = 0
        var last = ""
        for _ in 0..<90 {
            let word = try next(.majesty)
            XCTAssertNotEqual(word, last)
            if word.contains(".majesty__") { named += 1 }
            last = word
        }
        XCTAssertTrue(named > 10 && named <= 45)
        for title in [nil, AddressTitle.boss, .bruh] {
            let a = try next(title)
            let b = try next(title)
            XCTAssertNotEqual(a, b)
            XCTAssertFalse(a.contains(".majesty__") || b.contains(".majesty__"))
        }
    }

    func testNeutralCancellationAndEveryNotificationHaveDistinctPlainLines() throws {
        var rotation = Voice.NotificationRotation(seed: 22)
        for kind in ["meeting", "reminder", "invitation", "cancelled", "briefing", "mail"] {
            var choices = Set<String>()
            for _ in 0..<4 {
                let line = try XCTUnwrap(rotation.pick(kind, title: nil, frequency: .always, swearing: false, explicitMail: false))
                XCTAssertTrue(line.id.hasPrefix("notice." + kind + "."))
                XCTAssertFalse(line.explicit || line.id.contains(".majesty__"))
                if kind == "cancelled" { XCTAssertTrue(line.id.hasSuffix("__calm")) }
                choices.insert(line.id)
            }
            XCTAssertEqual(choices.count, 2)
        }
    }
}
