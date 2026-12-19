@main struct MailTests {
    static func main() throws {
        var w = MailWindow()
        let now = Date(timeIntervalSince1970: 1_810_050_000)
        func d(_ seconds: Double) -> Date { now.addingTimeInterval(seconds) }
        precondition(w.start(pid: 44, at: now) == d(-95))
        precondition(!w.record([105, 801], pid: 44, at: now), "First observation is silent")
        precondition(w.start(pid: 44, at: d(30)) == d(-30))
        precondition(!w.record([105], pid: 44, at: d(30)))
        precondition(!w.record([801,105], pid: 44, at: d(60)), "Flag toggle is silent")
        precondition(w.record([999,1000], pid: 44, at: d(90)), "Unread count unchanged but new IDs appeared")
        precondition(!w.record([999,1000], pid: 44, at: d(120)))
        precondition(!w.record([2000], pid: 44, at: d(200)), "Wake baseline")
        precondition(!w.record([3000], pid: 77, at: d(220)), "Mail restarted")
        precondition(w.record([3000,3001], pid: 77, at: d(250)))
        precondition(!w.record([1000], pid: 77, at: d(10)), "Clock moved backwards")
        typealias D = NSAppleEventDescriptor
        let list = D.list()
        precondition(MailReader.ids(list) == [])
        list.insert(D(int32: 811), at: 0)
        list.insert(D(int32: 1901), at: 0)
        list.insert(D(int32: 1901), at: 0)
        precondition(MailReader.ids(list) == [811,1901])
        list.insert(D(string: "wrong type"), at: 0)
        precondition(MailReader.ids(list) == nil)
        let direct = MailReader.query(since: now, until: d(30))!
        precondition(direct.descriptorType == typeObjectSpecifier)
        precondition(direct.forKeyword(AEKeyword(keyAEKeyData))?.typeCodeValue == 0x49442020)
        let messages = direct.forKeyword(AEKeyword(keyAEContainer))!
        precondition(messages.forKeyword(AEKeyword(keyAEDesiredClass))?.typeCodeValue == 0x6d737367)
        precondition(messages.forKeyword(AEKeyword(keyAEKeyForm))?.enumCodeValue == UInt32(formTest))
        precondition(messages.forKeyword(AEKeyword(keyAEContainer))?.forKeyword(AEKeyword(keyAEKeyData))?.typeCodeValue == 0x696e6d62)
        let predicate = messages.forKeyword(AEKeyword(keyAEKeyData))!
        precondition(predicate.descriptorType == typeLogicalDescriptor)
        precondition(predicate.forKeyword(AEKeyword(keyAELogicalOperator))?.enumCodeValue == UInt32(kAEAND))
        let terms = predicate.forKeyword(AEKeyword(keyAELogicalTerms))!
        precondition(terms.numberOfItems == 5)
        let expectedKeys: [UInt32] = [0x72647263,0x72647263,0x69737264,0x69736a6b,0x6973646c]
        let expectedOps = [kAEGreaterThanEquals,kAELessThanEquals,kAEEquals,kAEEquals,kAEEquals]
        for i in 0..<5 {
            let term = terms.atIndex(i+1)!
            precondition(term.descriptorType == typeCompDescriptor)
            let left = term.forKeyword(AEKeyword(keyAEObject1))!
            precondition(left.forKeyword(AEKeyword(keyAEContainer))?.descriptorType == UInt32(typeObjectBeingExamined))
            precondition(left.forKeyword(AEKeyword(keyAEKeyData))?.typeCodeValue == expectedKeys[i])
            precondition(term.forKeyword(AEKeyword(keyAECompOperator))?.enumCodeValue == UInt32(expectedOps[i]))
            let right = term.forKeyword(AEKeyword(keyAEObject2))!
            if i < 2 { precondition(right.dateValue == d(i == 0 ? 0 : 30)) }
            else { precondition(!right.booleanValue) }
        }
        print("PASS. Synthetic baselines, deduplication, clock change, flag changes, restart, malformed replies and eligible inbox field filters. No permission or event paths compiled in test.")
    }
}
