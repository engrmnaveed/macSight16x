// SPDX-License-Identifier: Apache-2.0

/// What has to hold of a run's findings (docs/planning/roadmap.md §2.3).
struct LabRules: Sendable {
    /// How far the share missed may be from spike S7's rule, in points: what the sampler's own measurement stayed
    /// within (docs/engineering/spikes/S7-no-entitlement.md, "Since this report").
    static let tolerance = 5.0

    /// How many connections of one length of life it takes to hold their share to the rule.
    static let fewest = 40

    /// The share of the connections of a watched session's short children that has to be seen, in per cent, by how many
    /// of them a shell starts at once, at the pace of `LabCheck.all`. Thirty-two at once are told and have no floor:
    /// one such burst alone asks for more than the fork watch's budget holds.
    static let floors: [Int: Double] = [1: 90, 8: 90]

    /// Whether the shares are held to the rule and the floors, or only told: they need enough connections of a kind.
    let holdsShares: Bool

    /// What does not hold, in words. Empty when everything does.
    func broken(_ found: Findings) -> [String] {
        var broken: [String] = []
        func hold(_ count: Int, _ what: String) {
            if count > 0 {
                broken.append("\(count) \(what)")
            }
        }
        if found.made == 0 || found.looks == 0 {
            broken.append("nothing was compared")
        }
        hold(found.wrongInAll, "reported under a session that is not theirs")
        hold(found.openAcrossALookUnseen, "open across a whole look and not reported")
        hold(found.openAcrossALookUnderNone, "open across a whole look and reported under no session, though in one")
        hold(found.longUnseenOutsideGaps, "long enough for every look, not reported, and in no gap")
        hold(found.spansWithoutAGap, "spans without a look of which no gap tells")
        hold(found.unmatched, "reported that nobody made, or twice")
        hold(found.neverEnded, "still open in the record long after they ended")
        hold(found.refused, "changes that the store would have refused")
        hold(found.browserFarEnds, "of the browser's stored with where they went")
        hold(found.farEndsLost, "of others than the browser stored without where they went")
        return holdsShares ? broken + shares(found) : broken
    }

    /// The shares that are too far off.
    private func shares(_ found: Findings) -> [String] {
        // Where gaps left too few to compare, the share says how busy the Mac was and nothing of the sampler.
        let lives = found.lives.sorted { $0.key < $1.key }.filter { _, life in
            life.made >= Self.fewest && abs(life.share - life.rule) > Self.tolerance
        }
        let children = found.children.sorted { ($0.key.hold, $0.key.atOnce) < ($1.key.hold, $1.key.atOnce) }
            .filter { kind, children in
                kind.isWatched && Self.floors[kind.atOnce].map { children.share < $0 } ?? false
            }
        return lives.map { hold, life in
            "the share missed of those held \(hold) ms is \(LabReport.percent(life.share)), and the rule gives "
                + LabReport.percent(life.rule)
        } + children.map { kind, children in
            "the share seen of short children held \(kind.hold) ms, \(kind.atOnce) at once, is "
                + "\(LabReport.percent(children.share)), below the floor"
        }
    }
}
