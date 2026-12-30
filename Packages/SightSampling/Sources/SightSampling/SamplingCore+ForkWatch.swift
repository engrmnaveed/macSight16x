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
    /// while a look is under way, nor after a look that failed until one completes: a look's reads hold the provider,
    /// and a round's events come after the look's.
    mutating func noteForkNotices(_ notices: ForkNotices) {
        guard !scheduler.isSwitchedOff else { return }
        forkWatch.note(notices)
    }

    /// Whether a look is under way.
    var isLookUnderWay: Bool {
        scheduler.isLookUnderWay
    }

    /// Notes that the look due at `elapsed` waits for the round of the fork watch under way: when the round completes,
    /// its end is the end of the work before that look. Nothing when no round is under way or no look is due.
    mutating func noteLookWaitsForRound(at elapsed: Duration) {
        guard isWatchRoundUnderWay, let due = scheduler.nextDue(), elapsed >= due else { return }
        lookWaitsForRound = true
    }

    /// The least time between a round and the latest look or round before it: a microsecond, well above the
    /// resolution of the stream's `Date`s, so two moments never read as one.
    static var roundMargin: Duration {
        .microseconds(1)
    }

    /// When the next round of the fork watch may begin, from the start, or `nil` when there is nothing to do, the
    /// provider is off, or rounds wait for a look to complete (`roundsWaitForLook`): when the fork watch has something
    /// due within its budget, and never within `roundMargin` of the time the latest look or round that sent its events
    /// began, so a round's moment always comes after the stream's latest. With `noticesWaiting`, notices wait with the
    /// watch that the core has not taken: then no later than when the budget holds a fork's round
    /// (`takesNotices(at:waiting:)`).
    func nextWatchDue(noticesWaiting: Bool = false) -> Duration? {
        guard !scheduler.isSwitchedOff, !roundsWaitForLook else { return nil }
        var due = forkWatch.nextDue()
        if noticesWaiting {
            let takeable = forkWatch.budget.ready(for: noticeRound)
            due = due.map { min($0, takeable) } ?? takeable
        }
        guard let due else { return nil }
        return lastEmittedElapsed.map { max(due, $0 + Self.roundMargin) } ?? due
    }

    /// Whether the provider takes the notices that wait with the watch at `elapsed`: not while rounds wait for a look
    /// to complete, and not until the budget holds a round with a fork's reads. Left with the watch, they do not wake
    /// the provider again however many come, so a fork storm costs the provider nothing while the budget refills.
    ///
    /// `waiting` says notices wait. Left for want of budget, they are counted once until they are taken
    /// (`ForkWatchCounts.noticesHeldBack`), and the time they waited is added when they are, or when the provider is
    /// turned off (`ForkWatchCounts.noticesHeldBackFor`): a child that starts and ends while they wait is in no other
    /// count. Left because a look failed, they are not counted there. Held back, they are a sign that the watch is at
    /// its limit (`LimitSpan`).
    mutating func takesNotices(at elapsed: Duration, waiting: Bool) -> Bool {
        guard !roundsWaitForLook else { return false }
        guard forkWatch.budget.available(at: elapsed) >= noticeRound else {
            if waiting, noticesHeldBackSince == nil {
                forkWatch.counts.noticesHeldBack += 1
                noticesHeldBackSince = elapsed
                forkWatch.noteLimit(from: elapsed, to: elapsed)
            }
            return false
        }
        endNoticesHeldBack(at: elapsed)
        return true
    }

    /// The notices the budget held back are taken, or let go, at `elapsed`: how long they waited is added. The watch
    /// was at its limit for as long as the budget held no round for them, which a look that failed meanwhile does not
    /// make longer.
    internal mutating func endNoticesHeldBack(at elapsed: Duration) {
        guard let since = noticesHeldBackSince else { return }
        forkWatch.counts.noticesHeldBackFor += max(.zero, elapsed - since)
        forkWatch.noteLimit(from: since, to: min(elapsed, forkWatch.budget.ready(for: noticeRound)))
        noticesHeldBackSince = nil
    }

    /// What a round that takes a fork costs, in reads.
    private var noticeRound: Int {
        forkWatch.budget.perRound + ForkWatchState.Cost.forkedParent
    }

    /// Begins a round of the fork watch at `elapsed`, the time just read from the clock, and plans its reads; `nil`,
    /// with nothing changed, when none may begin then: a look or a round is under way, the provider is off or has not
    /// completed a look yet, the latest look did not complete and none has since (`roundsWaitForLook`), it is within
    /// `roundMargin` of the latest look or round, or nothing is due within the budget.
    mutating func beginWatchRound(at elapsed: Duration) -> WatchRoundPlan? {
        guard !scheduler.isLookUnderWay, !isWatchRoundUnderWay, !scheduler.isSwitchedOff, !roundsWaitForLook,
              let lastEmittedElapsed, elapsed >= lastEmittedElapsed + Self.roundMargin
        else { return nil }
        let plan = forkWatch.plan(
            at: elapsed,
            knownPIDs: { [state] in Set(state.running.keys.map(\.pid)).union(state.waiting.keys.map(\.pid)) },
            recorded: { [state] key in state.running[key].map(state.facts(saying:)) },
            personUserID: state.configuration.personUserID,
            socketLimit: socketLimit
        )
        watchRoundBegan = plan?.elapsed
        return plan
    }

    /// Runs the round's pass on what it read and the signatures a look has told, gives every subscriber the round's
    /// events, and says what to stop watching. Its exits are held for subscribers as a look's are, so a resync stays
    /// in ancestor order.
    ///
    /// `endedAt` is the time just read from the clock. If a look that came due waits for this round to end
    /// (`noteLookWaitsForRound(at:)`, or a begin refused while the round was under way), the schedule counts the
    /// round's end as the end of the work before that look, so a look the round made late says the provider fell
    /// behind (`overran`, a gap `fellBehind`), never that it was not running.
    mutating func completeWatchRound(
        _ plan: WatchRoundPlan,
        read: WatchRoundRead,
        signatures: [ProcessKey: SignatureReading],
        endedAt: Duration
    ) -> WatchRoundCompletion {
        watchRoundBegan = nil
        if lookWaitsForRound {
            noteRoundHeldLook(until: endedAt)
        }
        lookWaitsForRound = false
        // A round holds in the table what the last look or round held, which covers every exit a subscriber has still
        // to be given, so it never reads the subscribers' buffers for them (§16.9).
        let outcome = state.watchRound(
            at: time.moment(afterElapsed: plan.elapsed),
            found: RoundFindings(
                children: read.children,
                rereads: read.rereads,
                exits: plan.exits,
                sockets: read.sockets,
                signing: toldAlready(signatures, of: read.rereads.keys)
            ),
            keepingExits: !processBuffers.isEmpty
        )
        var taken = read
        if outcome.isCompleted {
            lastEmittedElapsed = plan.elapsed
            lookLimit.note(roundAt: plan.elapsed)
            deliver(outcome)
        } else {
            // Nothing of it was sent: its children are not polled as if they had been reported.
            taken.children = []
        }
        let stops = forkWatch.complete(plan, read: taken, isOn: !scheduler.isSwitchedOff)
        return WatchRoundCompletion(outcome: outcome, stops: stops)
    }

    /// Of the signatures known, those of these processes that a look has told. A round reads a few processes, so one
    /// read since the last look waits for the next, which tells it with those of the processes above: told alone, an
    /// agent could be known before the agent that started it (`SigningBook`).
    private func toldAlready(
        _ signatures: [ProcessKey: SignatureReading],
        of keys: some Sequence<ProcessKey>
    ) -> [ProcessKey: SignatureReading] {
        keys.reduce(into: [:]) { told, key in
            if (state.running[key] ?? state.waiting[key])?.signing.isKnown == true {
                told[key] = signatures[key]
            }
        }
    }
}
