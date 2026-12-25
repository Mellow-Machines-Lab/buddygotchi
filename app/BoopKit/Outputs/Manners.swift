import MellowHarness

/// The pack's manners (`steering/manners.md`): what Boop does at the small
/// moments no brain is asked about and how it takes a finish, by what is
/// true then. Code says what is
/// true, as tags, and plays the way picked; which way goes with what is the
/// file's, a mood's too, so changing it needs no code.
public struct Manners: Equatable, Sendable {
    let rows: [TaggedLine]

    public init(_ rows: [TaggedLine] = []) { self.rows = rows }

    /// The moments, each the first tag of its rows.
    enum Moment: String, CaseIterable { case lock, unlock, hush, poked, greet, hello, working, world, thanks, idle, finish, card, line, ask, limit }

    /// The way of the first row of `moment` whose other tags are all true
    /// in the lasting `mood`, given the ones `on`, or nil with none.
    func way(_ moment: Moment, _ on: [String?] = [], mood: String?) -> String? {
        let on = Set([moment.rawValue] + on.compactMap { $0 } + Self.tags(mood))
        return rows.first { $0.tags.first == moment.rawValue && $0.fits(on) }?.text
    }

    /// The tags a mood gives every moment: its id, and `low` for a low one.
    static func tags(_ mood: String?) -> [String] {
        (mood.map { [$0] } ?? []) + (Fit.low(mood) ? [MomentOutput.lowTag] : [])
    }

    /// A way that means the mood's own, its face or the mood itself.
    static let own = "own"
}
