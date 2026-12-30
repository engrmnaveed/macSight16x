// SPDX-License-Identifier: Apache-2.0

import SightNet
import SightSampling

extension SampledWorld {
    /// One look that completed, as the plain rule for the cap on sockets needs it: when it began, in milliseconds,
    /// whether it left one of the person's programs unread, and whether it sent a gap on the connection stream.
    struct CompletedLook {
        let began: Int64
        let isCut: Bool
        let hasGap: Bool
    }

    /// When programs went unread, from the first look to the last, written plainly: from each look that left one unread
    /// to the next look, or for that look alone where a gap tells what came after it; and those less than a minute
    /// apart as one. In milliseconds.
    static func unreadTimes(_ looks: [CompletedLook]) -> [ClosedRange<Int64>] {
        var times: [ClosedRange<Int64>] = []
        for (index, look) in looks.enumerated() where look.isCut {
            let next = looks.dropFirst(index + 1).first
            let end = next.map { $0.hasGap ? look.began : $0.began } ?? look.began
            if let last = times.last, look.began - last.upperBound < 60000 {
                times[times.count - 1] = last.lowerBound ... max(last.upperBound, end)
            } else {
                times.append(look.began ... end)
            }
        }
        return times
    }

    /// Notes a look with the rule under test and with the plain one, and compares the two. The plain one takes nothing
    /// from the pass: what it left unread and what it sent are the plain rules' own.
    mutating func checkLookLimit(_ outcome: LookOutcome, _ expected: PlainSampler.Expected, began: Int64) {
        guard outcome.isCompleted else { return }
        let hasGap = outcome.connectionEvents.first?.reportedGap != nil
        lookLimit.note(
            lookAt: .milliseconds(began),
            isCut: outcome.counts?.socketsHitCap == true,
            gapFrom: hasGap ? completed.last.map { .milliseconds($0.began) } : nil
        )
        completed.append(CompletedLook(
            began: began,
            isCut: expected.counts?.socketsHitCap == true,
            hasGap: expected.connectionEvents.contains { $0.reportedGap != nil }
        ))
        let times = Self.unreadTimes(completed)
        let latest = times.last.map {
            LimitSpan(from: .milliseconds($0.lowerBound), to: .milliseconds($0.upperBound))
        }
        if lookLimit.span != latest {
            mismatches.append("seed \(seed), look \(looks): the time programs went unread differs")
        }
        if times.count > 1 {
            cases.insert("programs went unread twice, more than a minute apart")
        }
        if completed.dropLast().last?.isCut == true {
            cases.insert(hasGap ? "a gap after a look at its cap" : "a look right after one at its cap")
        }
    }
}
