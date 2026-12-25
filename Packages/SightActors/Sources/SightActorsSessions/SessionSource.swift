// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore

/// Where the app reads agent sessions: the session engine's sessions as a stream of events, a snapshot, and the
/// resolver's answer for one process (actors-and-agents §4, "The seam").
///
/// The stream follows the process provider's contract one level up (architecture §16.2), and `SessionStreamAudit`
/// checks every rule below on any stream of session events.
///
/// **The opening.** Each call to `events()` is a new reader. Its stream starts with `opened` for every session the
/// engine keeps, each as it stands, ended ones included, an outer session before every session inside it, then the
/// `resynchronized` marker. A reader that joins late gets no earlier history; the store keeps that (M2-07).
///
/// **One life per session.** A session, keyed on its `SessionRoot`, is reported `opened`, then `changed` each time a
/// fact other than time changes, then `ended` once, with its final record. An `opened` whose life is already over is
/// the whole of that life. Nothing comes for a session before it opened or after its life is over.
///
/// **Outer before inner.** In the opening and a resync, an outer session comes before every session that names it
/// among its bounds; outside them, so do the sessions opened in one step, as one moment is resolved. The engine starts
/// a session when an answer names it as a process's own, so a session that a walk named only as an outer one may open
/// in a later step than a session inside it, and two steps can carry one time: a reader never takes sessions opened at
/// one time to come outer before inner.
///
/// **Time.** Every session event carries the moment it reports, on the process stream's clock: the latest moment the
/// engine had. Outside the opening and a resync the moments never go back, a gap reports its start and then its end,
/// and nothing after a gap reports a moment before its end. A session's durations use these moments, never the start
/// time in a process key, which is the kernel's wall clock.
///
/// **Gaps.** The provider's gaps are passed on as they came, and when the owner subscribes to the provider again, a
/// gap with the owner's reason covers the time between. A gap is not an end: what was going on before it is going on
/// after it until an event says otherwise. What the engine counts against a session (`AgentSession.gaps`), marks as
/// not known (`boundsAreKnown`) or as an end inside a gap (`AgentSession.End.isInsideGap`) reaches the reader as the
/// engine has it: the seam never turns "not known" into a value, and never says a session ended that the engine did
/// not end.
///
/// **When observing stops.** When the provider's stream ends, every reader is told at once, once, with
/// `notObserving(since:)`, the last moment observed, and `SessionSnapshot.notObservedSince` says the same. Nothing
/// else comes until a gap that starts at that moment, sent once observing has resumed, with what changed after it.
/// Meanwhile a reader shows every session as not known since that moment, never as running now, idle or ended.
///
/// **Falling behind.** A reader holds at most `ProviderStream.bufferLimit` events it has not read. When that buffer is
/// full, everything not yet delivered is discarded, never the oldest alone. When the reader next asks, it is given:
/// 1. a gap with the reason `subscriberFellBehind`, from the moment of the last event it was given to the moment the
///    resync describes;
/// 2. the resync: `opened` for every session going on, as it stands, which reads as a change for one the reader held,
///    and `ended` with the final record of each session it held going on that the engine has ended and still keeps,
///    an outer session before every session inside it; nothing else;
/// 3. `resynchronized`.
///
/// A session the reader held going on that the resync neither restates nor ends ended inside the gap: the engine
/// ended it and no longer keeps it. A session that began and ended while the reader was behind may be left out. A
/// reader that falls behind again before the marker voids the resync: a new gap from the end of the one before, and a
/// new resync. The provider's own resync reaches every reader the same way: its gap, from the last moment the reader
/// was given, then the resync, then the marker. So does a session going on that the engine let go of before its end
/// could be reported, which happens only when more ended sessions than the engine keeps end at one moment.
public protocol SessionSource: Sendable {
    /// A new stream of sessions, under the contract above. It ends only when its reader stops, the source stops, or the
    /// source forgets everything, as after the person deleted it (`AnsweredSessions.forgetEverything()`): a reader that
    /// goes on asks for a new stream then, which starts with the new opening, and drops what it was given before.
    func events() -> AsyncStream<SessionEvent>

    /// Every session kept as of the last moment observed, an outer session before every session inside it, with the
    /// latest moment, whether observing has stopped, and the counts. A screen works idle out at its own "now" from
    /// these, and while observing has stopped shows no session as running now, idle or ended.
    func snapshot() async -> SessionSnapshot

    /// The resolver's latest answer for a process, or why there is none. Never a guess.
    func attribution(of process: ProcessKey) async -> SessionAttribution
}
