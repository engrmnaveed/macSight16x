// SPDX-License-Identifier: Apache-2.0

/// What has to hold of a run's findings (docs/planning/roadmap.md §2.3).
struct LabRules: Sendable {
    /// How far the share missed may be from spike S7's rule, in points: what the sampler's own measurement stayed
    /// within (docs/engineering/spikes/S7-no-entitlement.md, "Since this report").
    static let tolerance = 5.0

    /// How many connections of one length of life it takes to hold their share to the rule.
    static let fewest = 40

    /// The share of the connections of one kind that has to be seen, in per cent, at the pace of `LabCheck.all`, or
    /// `nil` where the share is only told. Thirty-two at once have none, since the fork watch reads no more than 32
    /// children at a time, and the shell that starts them is one.
    static func floor(of kind: Findings.ChildKind) -> Double? {
        kind.isWatched && kind.atOnce <= 8 ? 90 : nil
    }

    /// Whether the shares can be judged on a Mac with these loads, at the start and at the end of a run: not where more
    /// threads want a core than there are cores, or where that is not known. The fork watch then comes too late for
    /// children that end in milliseconds, with nothing wrong in Sight.
    static func canJudgeShares(loads: [Double?], cores: Int) -> Bool {
        loads.allSatisfy { load in load.map { $0 <= Double(cores) } ?? false }
    }

    /// Whether the shares are held to the rule and the floors, or only told: they need enough connections of a kind,
    /// and a Mac that is not busy.
    var holdsShares: Bool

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
        hold(found.serverEndsUnseen, "of the server's ends open across a whole look and not reported")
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
            .filter { kind, children in Self.floor(of: kind).map { children.share < $0 } ?? false }
        return lives.map { hold, life in
            "the share missed of those held \(hold) ms is \(LabReport.percent(life.share)), and the rule gives "
                + LabReport.percent(life.rule)
        } + children.map { kind, children in
            "the share seen of short children held \(kind.hold) ms, \(kind.atOnce) at once, is "
                + "\(LabReport.percent(children.share)), below the floor"
        }
    }
}
