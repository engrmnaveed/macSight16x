// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightFlows

/// When the sessions of a stored day began, where that can be told (store.md §15.12).
///
/// A source that is told of every start sees a session begin. One that looks from time to time does not: it finds the
/// session's first process at one look, and knows it for an agent once its signature has come. When that process began
/// is the kernel's word. It is when the session began only if the process had hardly time to run anything else before,
/// as a shell does that turns into the agent hours later. So it is taken only where the session was found before the
/// wait for a signature was over: counted from the start, or from the end of a gap that the start lies in and that a
/// look came before.
struct SessionBeginnings {
    /// By how many seconds the kernel's clock and that of the looks may have come apart unnoticed: as much as the day's
    /// clock takes for no difference. The two limits on what a process may have run before are drawn in by as much, so
    /// that up to there a start can only go untold. The one on a start after the sighting is let out by it: on clocks
    /// that differ by no more, no process truly began after it was found.
    static let play = DayClock.least

    /// When a session began.
    struct Beginning {
        /// By the Mac's clock.
        let date: Date
        /// Whether a source saw it begin. If not, its first process began then, and the session no earlier.
        let wasSeen: Bool
    }

    let frame: FlowDayFrame
    let clock: DayClock

    /// When a session began, or `nil` where that is not known.
    func beginning(of session: FlowSession) -> Beginning? {
        guard !session.firstSeenIsStart else {
            return Beginning(date: clock.shown(session.firstSeen), wasSeen: true)
        }
        let start = session.root.process.startDate
        return isStart(clock.stored(start), of: session) ? Beginning(date: start, wasSeen: false) : nil
    }

    /// Whether a session began when its first process did.
    private func isStart(_ start: Date, of session: FlowSession) -> Bool {
        let found = session.firstSeen
        let run = frame.runs.last { record in
            record.run.hasLooks && record.run.started <= found && record.progress.ended.map { found <= $0 } ?? true
        }
        // What ran before the source was read may have run anything, and one that began after it was found has another
        // clock's time.
        guard let run, start > run.run.started + Self.play, start <= found + Self.play else { return false }
        let wait = FlowPipeline.signatureWait / .seconds(1)
        return found.timeIntervalSince(start) <= wait - Self.play || frame.gaps.contains { gap in
            // The first look can come long after the run began, and a gap goes up to it then. No look came before that
            // one, which would have found the process. Where Sight was only at one of its limits, the looks came as
            // ever and saw every process, and the time it ends says nothing of one.
            gap.source == run.run.source && gap.stream == .processes && gap.reason.map(\.looksWentOn) != .known(true)
                && gap.from > run.run.started
                // The gap's end and the sighting are of one clock. One that began after the gap was found sooner still.
                && gap.from + Self.play <= start && found.timeIntervalSince(gap.to) <= wait
        }
    }
}
