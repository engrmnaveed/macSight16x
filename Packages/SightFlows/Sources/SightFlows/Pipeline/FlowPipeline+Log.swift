// SPDX-License-Identifier: Apache-2.0

import SightCore

extension FlowPipeline {
    /// Writes to the log what it did with the far ends, as numbers only.
    func logCounts() {
        let kept = core.counts.farEndsKept
        let notKept = core.counts.farEndsNotKept
        let takenBack = core.counts.farEndsTakenBack
        let unsettled = core.counts.farEndsUnsettled
        Self.log.notice("""
        Stopped. Far ends kept: \(kept.inSession, privacy: .public) in sessions, \
        \(kept.bySignature, privacy: .public) by signature, \(kept.byPath, privacy: .public) by path. \
        Not kept: \(notKept.browser, privacy: .public) of browsers, \
        \(notKept.lost, privacy: .public) not settled, \
        \(notKept.rootNotKnown, privacy: .public) of these in sessions whose root was not known, \
        \(notKept.sessionMayBeLost, privacy: .public) where a session may have been lost. \
        Taken back: \(takenBack.beforeStored, privacy: .public) before they were stored, \
        \(takenBack.afterStored, privacy: .public) after. Kept with no signature: \
        \(unsettled.unsigned, privacy: .public) that will have none, \
        \(unsettled.timeLimit, privacy: .public) after the longest wait, \
        \(unsettled.roomLimit, privacy: .public) for want of room, \(unsettled.quitting, privacy: .public) at the end
        """)
    }
}
