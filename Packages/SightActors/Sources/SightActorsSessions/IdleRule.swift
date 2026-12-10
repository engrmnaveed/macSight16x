// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The rule for when a session is idle (decision #60 c, actors-and-agents §4).
///
/// A session is idle after more than five minutes of observed time with no activity of a kind Sight covers. The quiet
/// is counted from the latest of three moments: the latest activity of any covered kind, the end of the latest gap in
/// observation (what happened inside a gap was not seen, so quiet is never counted from before it), and the moment the
/// session was first seen. With processes alone as the evidence, idle is not claimed.
///
/// It takes the time as an argument and reads no clock. Ask it about a running session: whether an ended one was idle
/// is not a question it answers.
///
/// **What the engine passes.** The time is stream time, never the wall clock. Pass a `now` no earlier than any moment
/// of
/// evidence, any gap's end and the first sighting: a moment dated after `now` is taken as at `now`, which can only keep
/// the session from being called idle, never make it so. Do not ask while a gap is still open, since its end is not
/// known yet: pass `latestGapEnd` once observing has resumed.
public enum IdleRule {
    /// How long the quiet must last, in seconds of observed time, before the session is idle: five minutes, a starting
    /// value to check on real installs. Exactly this long is not yet idle.
    public static let quietLimit: TimeInterval = 5 * 60

    /// What is known of whether a session is idle at `now`, on the stream's clock.
    ///
    /// `latestGapEnd` is the end of the latest gap in observation that overlaps the session, if there is one. A moment
    /// dated after `now` is taken as at `now`.
    public static func idleness(
        of activity: SessionActivity,
        firstSeen: Date,
        latestGapEnd: Date?,
        now: Date
    ) -> SessionIdleness {
        guard activity.canTellWorkingFromWaiting else { return .notCovered }
        var quietSince = firstSeen
        if let latest = activity.latestMoment, latest > quietSince {
            quietSince = latest
        }
        if let gapEnd = latestGapEnd, gapEnd > quietSince {
            quietSince = gapEnd
        }
        if quietSince > now {
            quietSince = now
        }
        if now.timeIntervalSince(quietSince) > quietLimit {
            return .idle(since: quietSince)
        }
        return .notIdle(quietSince: quietSince)
    }
}
