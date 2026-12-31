// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightSampling

/// The lab's findings in words and tables: counts, shares and times alone, never a path, a process or a port.
enum LabReport {
    static func percent(_ value: Double) -> String {
        String(format: "%.1f%%", value)
    }

    static func tenths(_ value: Double) -> String {
        String(format: "%.1f", value)
    }

    static func seconds(_ time: Duration) -> String {
        String(format: "%.1f s", time / .seconds(1))
    }

    /// The load of this Mac over the last minute: how many threads ran or waited for a core.
    static var load: Double? {
        var averages = [0.0]
        return getloadavg(&averages, 1) == 1 ? averages[0] : nil
    }

    /// How many cores this Mac has for them.
    static let cores = ProcessInfo.processInfo.activeProcessorCount

    static func text(load: Double?) -> String {
        load.map { String(format: "%.1f", $0) } ?? "not known"
    }

    /// The loads at the start and at the end of a run.
    static func line(loads: [Double?]) -> String {
        "Load: " + zip(loads, ["at the start", "at the end"]).map { "\(text(load: $0)) \($1)" }.joined(separator: ", ")
            + ", on \(cores) cores."
    }

    /// What the fork watch did, and what its budget kept it from.
    static func line(_ counts: ForkWatchCounts) -> String {
        "The fork watch: \(counts.rounds) rounds, \(counts.reads) reads, \(counts.childrenRead) children read, "
            + "\(counts.childrenLeftToPass) left to the looks. For want of budget \(counts.pollsPutOff) polls were put "
            + "off, and notices waited \(counts.noticesHeldBack) times, \(seconds(counts.noticesHeldBackFor)) in all."
    }

    /// Everything that a run found.
    static func lines(_ found: Findings) -> [String] {
        whose(found) + looks(found) + lives(found) + children(found)
    }

    /// What does not hold, or that everything does that was judged.
    static func verdict(_ broken: [String], isWhole: Bool = true) -> [String] {
        guard broken.isEmpty else { return ["DOES NOT HOLD:"] + broken.map { "  - " + $0 } }
        return [isWhole ? "Holds." : "Holds, but for the shares, which were not judged."]
    }

    private static func whose(_ found: Findings) -> [String] {
        [
            "Connections: \(found.made) made, \(found.seen) reported, \(found.right) of them where they belong, "
                + "\(found.wrongInAll) under a wrong session, \(found.underNoneInAll) under none though in one.",
            byOwner("Under a wrong session", found.wrong),
            byOwner("Under none though in one", found.underNone),
            "Open across a whole look: \(found.openAcrossALook), of which \(found.openAcrossALookUnseen) not reported "
                + "and \(found.openAcrossALookUnderNone) under none though in one.",
            "Long enough for every look: \(found.long), of which \(found.longUnseenOutsideGaps) missed outside a gap.",
            "The server's own ends: \(found.serverEnds) reported, \(found.serverEndsUnderASession) of them under a "
                + "session. Open across a whole look and not reported: \(found.serverEndsUnseen).",
            "The browser's: \(found.browserMade) made, \(found.browserSeen) reported, \(found.browserFarEnds) with "
                + "where they went. Others without it: \(found.farEndsLost).",
            "Reported and not made: \(found.unmatched). Never ended: \(found.neverEnded). "
                + "Refused changes: \(found.refused). Answers not final: \(found.provisional).",
        ].compactMap(\.self)
    }

    private static func byOwner(_ what: String, _ counts: [LabOwner: Int]) -> String? {
        let parts = counts.filter { $0.value > 0 }.map { "\($0.key.rawValue) \($0.value)" }.sorted()
        return parts.isEmpty ? nil : "  \(what): " + parts.joined(separator: ", ") + "."
    }

    private static func looks(_ found: Findings) -> [String] {
        [
            "Looks: \(found.looks). Spans without one: \(found.spansWithoutALook), of which \(found.spansWithoutAGap) "
                + "in no gap. Gaps: \(found.gaps).",
        ]
    }

    private static func lives(_ found: Findings) -> [String] {
        guard !found.lives.isEmpty else { return [] }
        let rows = found.lives.sorted { $0.key < $1.key }.map { hold, life in
            "| \(hold) ms | \(life.made) | \(percent(life.share)) | \(percent(life.rule)) |"
        }
        return ["", "| Held | Made | Missed | By the rule |", "|---|---|---|---|"] + rows
            + ["Left out, since a gap tells of them: \(found.livesInAGap)."]
    }

    private static func children(_ found: Findings) -> [String] {
        guard !found.children.isEmpty else { return [] }
        let order = { (kind: Findings.ChildKind) in (kind.isWatched ? 0 : 1, kind.hold, kind.atOnce) }
        let rows = found.children.sorted { order($0.key) < order($1.key) }.map { kind, children in
            "| \(kind.hold) ms | \(kind.atOnce) | \(kind.isWatched ? "yes" : "no") | \(children.made) "
                + "| \(children.seen) | \(percent(children.share)) |"
        }
        return ["", "| `curl` held | At once | Watched session | Made | Seen | Share |", "|---|---|---|---|---|---|"]
            + rows
    }
}
