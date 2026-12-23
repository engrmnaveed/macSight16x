// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightExplain
import SightPolicy

/// What the hold prompt's panel shows, and which clicks on it count (C1, `docs/engineering/views.md` §12.12).
///
/// The app's panel only reports what happens to it and draws what this says, so a test can drive every rule without a
/// window. It has no clock: every call takes the steady reading it is made at (`HoldMoment.steady`), in microseconds.
///
/// Its rules are there so that nobody's click answers something they had not read:
/// - A click counts once what is under the pointer has stood still for a second (`settlesAfter`): since the hold was
///   first drawn, since the panel moved, since the prompt came back in sight, and since the step for the scope opened
///   or closed. Before that, the controls look the same and do nothing.
/// - An answer that allows waits its second again each time the hold grows, and none is taken while the prompt cannot
///   be seen. Keep stopped does not wait again, so a program that keeps adding flows can only delay being allowed.
/// - An answer is for the hold and the flows that were drawn. A click on a hold that has gone answers nothing.
/// - One answer is out at a time, whichever hold it was for. At the deadline the answers stop taking clicks, and
///   whoever decides ends the hold.
public struct HoldPanel: Sendable, Equatable {
    /// How long what is under the pointer must have stood still before a click on it counts: one second.
    public static let settlesAfter: Int64 = PolicyTime.microsecondsPerSecond

    /// How long a notice stands in place of a hold that has ended: four seconds.
    public static let noticeLasts: Int64 = 4 * PolicyTime.microsecondsPerSecond

    /// How long the notice of a change that could not be taken back stands by itself: ten seconds, for its three
    /// sentences.
    public static let undoNoticeLasts: Int64 = 10 * PolicyTime.microsecondsPerSecond

    /// What the panel holds.
    public enum Content: Sendable, Equatable {
        /// The prompt of a hold that waits.
        case hold(HoldPrompt)
        /// What became of a hold that ended before the person's answer reached it, or of a change that answer made.
        case notice(HoldNotice)
    }

    /// What the window is to do.
    public enum Change: Sendable, Equatable {
        /// Come on screen, with `content`.
        case show
        /// Stay where it is and draw `content` again.
        case redraw
        /// Go. Whoever holds the words of the prompt drops them now.
        case close
    }

    private enum State: Sendable, Equatable {
        case closed
        case hold(Drawn)
        case notice(HoldNotice, until: Int64)
    }

    /// A hold on screen.
    private struct Drawn: Sendable, Equatable {
        var prompt: HoldPrompt
        var isInSight: Bool
        /// Since when nothing under the pointer has moved.
        var still: Int64
        /// Since when an answer that allows would let go what it would now.
        var settled: Int64
        var isAddingToScope = false
        /// What the person answered, unless that could not be carried out and they may answer again.
        var answered: HoldChoice?
        var wasRefused = false
        /// What there will be to say if the answer that is out was not taken: the queue has ended the hold meanwhile.
        var late: HoldNotice?
    }

    private var state = State.closed

    /// Whether an answer was given to carry out and nothing has come of it yet.
    private var isAnswerOut = false

    /// What there is to say of a change that did not count and could not be taken back: an entry or a permission that
    /// may still apply. It is kept until it has stood by itself for its time, or the change is undone.
    private var owed: HoldNotice?

    /// Makes a panel that is closed.
    public init() {}

    /// What the panel holds, or `nil` while it is closed.
    public var content: Content? {
        switch state {
        case .closed: nil
        case let .hold(drawn): .hold(drawn.prompt)
        case let .notice(notice, _): .notice(notice)
        }
    }

    /// Whether the step for the scope stands in place of the answers (`HoldText.ScopeStep`).
    public var isAddingToScope: Bool {
        drawn?.isAddingToScope ?? false
    }

    /// The line on a hold, which still waits, about the last answer: that it could not be carried out, or, whichever
    /// hold it was for, that what it changed may still apply. `nil` when there is nothing to say.
    public var refusal: HoldNotice? {
        guard let drawn else { return nil }
        guard owed == nil, drawn.wasRefused else { return owed }
        return drawn.prompt.choices.contains(.allowOnce) ? .changeRefused : .changeRefusedNothingWaits
    }

    /// The steady reading at which `advance` has something to do with nothing else happening, or `nil`. The countdown
    /// is not among them: it is drawn from the prompt's own deadline.
    public var nextMoment: Int64? {
        guard case let .notice(_, until) = state else { return nil }
        return until
    }

    private var drawn: Drawn? {
        guard case let .hold(drawn) = state else { return nil }
        return drawn
    }
}

// MARK: What waits

public extension HoldPanel {
    /// Takes in the queue as it stands, after anything that happened to it.
    ///
    /// - Parameters:
    ///   - queue: The queue the prompt is shown from.
    ///   - ends: The holds that ended since the last call. One of them tells of an answer that came too late.
    ///   - now: The moment.
    mutating func follow(_ queue: HoldQueue, ends: [HoldEnd] = [], at now: Int64) -> Change? {
        guard let prompt = queue.prompt else { return leave(ends, at: now) }
        // The next hold comes at once, and what became of the last one is not said on it: it would read as this one's.
        guard var drawn, drawn.prompt.hold == prompt.hold else {
            let wasClosed = state == .closed
            state = .hold(Drawn(prompt: prompt, isInSight: queue.sight == .inSight, still: now, settled: now))
            return wasClosed ? .show : .redraw
        }
        let before = drawn
        if Self.grew(drawn.prompt, to: prompt) {
            drawn.settled = now
        }
        if queue.sight == .inSight, !drawn.isInSight {
            drawn.still = now
        }
        drawn.prompt = prompt
        drawn.isInSight = queue.sight == .inSight
        guard drawn != before else { return nil }
        state = .hold(drawn)
        return .redraw
    }

    /// Takes in the time alone: a notice that has stood long enough goes.
    mutating func advance(to now: Int64) -> Change? {
        guard case let .notice(notice, until) = state, now >= until else { return nil }
        if notice == owed {
            owed = nil
        }
        state = .closed
        return .close
    }

    /// Takes in that the panel moved: the item did, or a display came or went.
    mutating func moved(at now: Int64) {
        guard var drawn else { return }
        drawn.still = now
        state = .hold(drawn)
    }

    /// Nothing waits any more. The panel closes, or says for a moment that an answer came too late, or that what it
    /// changed may still apply. For that last one it comes even where it had closed.
    ///
    /// It says that an answer came too late only once the reply is in. At the deadline the app's own look at its queue
    /// can end a hold whose answer was taken just before, with the word of it still on the way. Until then the hold
    /// stands as it was drawn.
    private mutating func leave(_ ends: [HoldEnd], at now: Int64) -> Change? {
        switch state {
        case .closed:
            guard let owed else { return nil }
            stand(owed, for: Self.undoNoticeLasts, at: now)
            return .show
        case let .notice(notice, _):
            guard let owed, owed != notice else { return advance(to: now) }
            stand(owed, for: Self.undoNoticeLasts, at: now)
            return .redraw
        case var .hold(drawn):
            if let answered = drawn.answered, let end = ends.first(where: { $0.hold == drawn.prompt.hold }) {
                drawn.late = Self.notice(end.ending, answered)
            }
            if drawn.late != nil, isAnswerOut {
                state = .hold(drawn)
                return nil
            }
            guard let notice = owed ?? drawn.late else {
                state = .closed
                return .close
            }
            stand(notice, for: owed == nil ? Self.noticeLasts : Self.undoNoticeLasts, at: now)
            return .redraw
        }
    }

    private mutating func stand(_ notice: HoldNotice, for time: Int64, at now: Int64) {
        let until = now.addingReportingOverflow(time)
        state = .notice(notice, until: until.overflow ? .max : until.partialValue)
    }

    /// What to say of a hold that nobody's answer ended, though the person gave one, or `nil` where it came to what
    /// they asked for. That nothing was added or allowed is true once the change was taken back; where it could not
    /// be, `owed` is said instead.
    private static func notice(_ ending: HoldEnding, _ answered: HoldChoice) -> HoldNotice? {
        switch ending {
        case .keptStopped, .allowedOnce, .allowedForSession, .addedToScope, .stoppedByPause: nil
        case .timedOut(.stop), .noApp(.stop), .noRoom(.stop): stopped(answered)
        case .timedOut(.pass), .noApp(.pass), .noRoom(.pass): wentThrough(answered)
        }
    }

    private static func stopped(_ answered: HoldChoice) -> HoldNotice? {
        switch answered {
        case .keepStopped: nil
        case .allowOnce: .alreadyStopped
        case .allowForSession: .alreadyStoppedNotForSession
        case .addToScope: .alreadyStoppedNotAdded
        }
    }

    private static func wentThrough(_ answered: HoldChoice) -> HoldNotice? {
        switch answered {
        case .keepStopped: .alreadyWentThrough
        case .allowOnce: nil
        case .allowForSession: .alreadyWentThroughNotForSession
        case .addToScope: .alreadyWentThroughNotAdded
        }
    }

    /// Whether an answer that allows would now let go more than before, or stands somewhere else. A flow's port and
    /// amount are fixed as it joins, so a new port or a larger amount is always a new flow's.
    private static func grew(_ old: HoldPrompt, to new: HoldPrompt) -> Bool {
        !Set(new.flows).isSubset(of: old.flows) || !Set(new.alsoWaiting).isSubset(of: old.alsoWaiting)
            || new.choices != old.choices
    }
}

// MARK: What the person does

public extension HoldPanel {
    /// Takes a click on an answer, and gives the answer to carry out, or `nil` for a click that does not count.
    /// `answered` takes in what came of it.
    ///
    /// - Parameters:
    ///   - choice: What the control answers.
    ///   - hold: The hold the control was drawn for (`HoldText.hold`).
    ///   - now: The moment.
    mutating func press(_ choice: HoldChoice, on hold: HoldID, at now: Int64) -> PromptAnswer? {
        guard var drawn = still(hold, at: now), !isAnswerOut, drawn.answered == nil,
              drawn.prompt.choices.contains(choice), drawn.isAddingToScope == (choice == .addToScope),
              now < drawn.prompt.deadline
        else { return nil }
        if choice != .keepStopped {
            guard drawn.isInSight, Self.hasStood(since: drawn.settled, at: now) else { return nil }
        }
        drawn.answered = choice
        drawn.wasRefused = false
        state = .hold(drawn)
        isAnswerOut = true
        return PromptAnswer(prompt: drawn.prompt, choice: choice)
    }

    /// Takes a click on the pause, and gives whom to pause, or `nil` for a click that does not count. It is no answer
    /// to the hold: a pause ends it, and the queue says so.
    func pressPause(on hold: HoldID, at now: Int64) -> ActorRef? {
        still(hold, at: now)?.prompt.owner
    }

    /// Takes a click on "Add to scope…" or on "Back": the step opens in place of the answers, or closes. What comes
    /// under the pointer then waits its second, so that a double click answers nothing.
    mutating func setAddingToScope(_ isAdding: Bool, on hold: HoldID, at now: Int64) -> Change? {
        guard var drawn, drawn.prompt.hold == hold, drawn.answered == nil, drawn.isAddingToScope != isAdding,
              !isAdding || drawn.prompt.choices.contains(.addToScope)
        else { return nil }
        drawn.isAddingToScope = isAdding
        drawn.still = now
        state = .hold(drawn)
        return .redraw
    }

    /// Takes in what came of an answer. The hold it was for may have gone from the panel by then.
    ///
    /// - Parameters:
    ///   - answer: The answer, as `press` gave it.
    ///   - result: What came of it.
    ///   - queue: The queue, which has taken the reply in already.
    ///   - now: The moment.
    mutating func answered(
        _ answer: PromptAnswer,
        _ result: HoldAnswering.Result,
        _ queue: HoldQueue,
        at now: Int64
    ) -> Change? {
        let outcome = result.outcome
        let line = refusal
        isAnswerOut = false
        if result.mustSendAgain {
            owed = answer.choice == .addToScope ? .scopeNotUndone : .sessionNotUndone
        } else if outcome.sentPolicy(for: answer.choice) {
            owed = nil
        }
        let change = follow(queue, ends: outcome.ends, at: now)
        guard var drawn, drawn.prompt.hold == answer.prompt.hold, outcome.mayAnswerAgain else {
            return change ?? (refusal == line ? nil : .redraw)
        }
        drawn.answered = nil
        drawn.wasRefused = outcome.isChangeRefused
        drawn.settled = now
        if drawn.isAddingToScope {
            // The line speaks of the answers, so they take the step's place again.
            drawn.isAddingToScope = false
            drawn.still = now
        }
        state = .hold(drawn)
        return .redraw
    }

    /// Takes in that a change which could not be taken back has been since, everywhere. The line about it goes from a
    /// hold. A notice that stands already stands its time.
    mutating func undone() -> Change? {
        let line = refusal
        owed = nil
        return refusal == line ? nil : .redraw
    }

    /// The hold a control was drawn for, if it is still the one on screen and has stood long enough.
    private func still(_ hold: HoldID, at now: Int64) -> Drawn? {
        guard let drawn, drawn.prompt.hold == hold, Self.hasStood(since: drawn.still, at: now) else { return nil }
        return drawn
    }

    private static func hasStood(since start: Int64, at now: Int64) -> Bool {
        let stood = now.subtractingReportingOverflow(start)
        return !stood.overflow && stood.partialValue >= settlesAfter
    }
}

private extension HoldAnswering.Outcome {
    /// The holds that ended by the time of the reply, if one came.
    var ends: [HoldEnd] {
        switch self {
        case .refused: []
        case let .replied(reply): reply.ends
        }
    }

    /// Whether the hold still waits, so that the person can answer it again. One that does not wait has ended, and its
    /// end is on its way to the panel.
    var mayAnswerAgain: Bool {
        switch self {
        case .refused: true
        case let .replied(reply): reply.result == .choiceNotOffered || reply.result == .grantDoesNotFit
        }
    }

    /// Whether an answer led to a whole policy being stored and sent, whatever became of its own change. An answer that
    /// lasts did where a reply came, since it changes the policy before the hold is answered.
    func sentPolicy(for choice: HoldChoice) -> Bool {
        switch (self, choice) {
        case (.refused, _), (_, .keepStopped), (_, .allowOnce): false
        case (.replied, .allowForSession), (.replied, .addToScope): true
        }
    }

    /// Whether the change to the policy that the answer needs was not made.
    var isChangeRefused: Bool {
        switch self {
        case .refused: true
        case let .replied(reply): reply.result == .grantDoesNotFit
        }
    }
}
