// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet

/// What a completed round of the fork watch asks of the provider: the processes to stop watching, and to forget.
public struct WatchRoundCompletion: Sendable, Equatable {
    /// What the round's pass produced.
    public var outcome: LookOutcome

    /// The processes the fork watch is to stop watching now: they exited, read gone, or the provider was turned off.
    public var stops: [ProcessKey]

    /// The processes the provider's table let go of, which the signing queue forgets.
    public var released: [ProcessKey] {
        outcome.released
    }
}

public extension SamplingCore {
    /// Takes in what the fork watch received. The notices wait in the core until a round can begin, which is never
    /// while a look is under way: a look's reads hold the provider, and a round's events come after the look's.
    mutating func noteForkNotices(_ notices: ForkNotices) {
        guard !scheduler.isSwitchedOff else { return }
        forkWatch.note(notices)
    }

    /// Whether a look is under way.
    var isLookUnderWay: Bool {
        scheduler.isLookUnderWay
    }

    /// When the next round of the fork watch may begin, from the start, or `nil` when there is nothing to do or the
    /// provider is off: when the fork watch has something due, and never at or before the time the latest look or round
    /// that sent its events began, so a round's moment always comes after the stream's latest.
    func nextWatchDue() -> Duration? {
        guard !scheduler.isSwitchedOff, let due = forkWatch.nextDue() else { return nil }
        return lastEmittedElapsed.map { max(due, $0 + .nanoseconds(1)) } ?? due
    }

    /// Begins a round of the fork watch at `elapsed`, the time just read from the clock, and plans its reads; `nil`,
    /// with nothing changed, when none may begin then: a look or a round is under way, the provider is off or has not
    /// completed a look yet, or nothing is due.
    mutating func beginWatchRound(at elapsed: Duration) -> WatchRoundPlan? {
        guard !scheduler.isLookUnderWay, !isWatchRoundUnderWay, !scheduler.isSwitchedOff,
              let lastEmittedElapsed, elapsed > lastEmittedElapsed
        else { return nil }
        let plan = forkWatch.plan(
            at: elapsed,
            knownPIDs: { [state] in Set(state.running.keys.map(\.pid)).union(state.waiting.keys.map(\.pid)) },
            personUserID: state.configuration.personUserID,
            socketLimit: socketLimit
        )
        isWatchRoundUnderWay = plan != nil
        return plan
    }

    /// Runs the round's pass on what it read and the signatures known, gives every subscriber the round's events, and
    /// says what to stop watching. Its exits are held for subscribers as a look's are, so a resync stays in ancestor
    /// order.
    mutating func completeWatchRound(
        _ plan: WatchRoundPlan,
        read: WatchRoundRead,
        signatures: [ProcessKey: SignatureReading]
    ) -> WatchRoundCompletion {
        isWatchRoundUnderWay = false
        // A round holds in the table what the last look or round held, which covers every exit a subscriber has still
        // to be given, so it never reads the subscribers' buffers for them (§16.9).
        let outcome = state.watchRound(
            at: time.moment(afterElapsed: plan.elapsed),
            found: RoundFindings(
                children: read.children,
                rereads: read.rereads,
                exits: plan.exits,
                sockets: read.sockets,
                signing: signatures
            ),
            keepingExits: !processBuffers.isEmpty
        )
        var taken = read
        if outcome.isCompleted {
            lastEmittedElapsed = plan.elapsed
            deliver(outcome)
        } else {
            // Nothing of it was sent: its children are not polled as if they had been reported.
            taken.children = []
        }
        let stops = forkWatch.complete(plan, read: taken, isOn: !scheduler.isSwitchedOff)
        return WatchRoundCompletion(outcome: outcome, stops: stops)
    }
}
