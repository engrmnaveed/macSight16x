// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightExplain
import SightPolicy

/// What the hold prompt's panel shows, and which clicks on it count (C1, `docs/engineering/views.md` §12.12).
///
/// The app's panel only reports what happens to it and draws what this says, so a test can drive every rule without a
/// window. It has no clock: a call takes the steady reading it is made at (`HoldMoment.steady`), in microseconds, where
/// that matters.
///
/// Its rules are there so that nobody's click answers something they had not read:
/// - A click counts once what Sight put under the pointer has stood there for a second (`settlesAfter`): since the hold
///   was first drawn where it can be seen, and since the step for the scope opened or closed. Before that, the controls
///   look the same and do nothing.
/// - A second starts when what it is for is on the screen (`drew`), and a click is judged by when it was made, not by
///   when it is handled. So time the app's main thread is busy is taken off nobody's second.
/// - An answer that allows waits its second again with every change of the prompt, whatever it is, once the panel has
///   moved, and once it is back in sight. None is taken while the prompt cannot be seen. **Keep stopped and the pause
///   do not wait again**: the program that is held can cause the changes by opening and closing connections, any
///   program may be able to move or cover the panel, and either could else keep the person from ever stopping it. A
///   click that lands on either by mistake only stops something.
/// - So a program can keep the answers that allow from counting. A line above them says so and why, and that it can be
///   kept stopped (`heldBack`): at once where the panel moved or was out of sight, and after three seconds where the
///   prompt keeps changing.
/// - An answer is for the hold and the flows that were drawn, and an Add to scope for what its step named. A click on
///   a hold that has gone answers nothing.
/// - One answer is out at a time, whichever hold it was for. At the deadline the answers stop taking clicks, and
///   whoever decides ends the hold.
public struct HoldPanel: Sendable, Equatable {
    /// How long what is under the pointer must have stood still before a click on it counts: one second.
    public static let settlesAfter: Int64 = PolicyTime.microsecondsPerSecond

    /// How long a notice stands in place of a hold that has ended: four seconds.
    public static let noticeLasts: Int64 = 4 * PolicyTime.microsecondsPerSecond

    /// How long the notice of a change that could not be taken back stands by itself: ten seconds, for its two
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
        /// Stay where it is and draw `content` again, the words of a hold made anew.
        case redraw
        /// Go. Whoever holds the words of the prompt drops them now.
        case close
    }

    private enum State: Sendable, Equatable {
        case closed
        case hold(DrawnHold)
        case notice(HoldNotice, until: Int64)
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

    /// The lines on a hold, which still waits, in the order they are read: what came of an earlier answer, and that the
    /// step for the scope says something new. Most often there is none.
    public var lines: [HoldNotice] {
        [refusal, drawn?.setback == .stepChanged ? .stepChanged : nil].compactMap(\.self)
    }

    /// The one line above the answers: why those that allow do not count, where the prompt keeps changing, or the panel
    /// moved or was out of sight. Its own coming and going makes no answer wait.
    ///
    /// It stands two seconds from the last of what it speaks of, the one in which the answers wait and one more to
    /// click in, so that it does not blink where that goes on. There is none for a hold's own first second, which every
    /// hold has.
    public var heldBack: HoldNotice? {
        guard let drawn, drawn.answered == nil, drawn.offersToAllow else { return nil }
        // Changes last, and a move is over at once: where there are both, the line is about the changes.
        return switch (drawn.isBusy, drawn.isDisturbed, drawn.isAddingToScope) {
        case (true, _, false): .keepsChanging
        case (true, _, true): .keepsChangingInStep
        case (false, true, false): .moved
        case (false, true, true): .movedInStep
        case (false, false, _): nil
        }
    }

    /// The line on a hold about the last answer that lasts: that it could not be carried out, or, whichever hold it was
    /// for, that what it changed may still apply.
    var refusal: HoldNotice? {
        guard let drawn else { return nil }
        guard owed == nil, drawn.setback == .changeRefused else { return owed }
        return drawn.prompt.choices.contains(.allowOnce) ? .changeRefused : .changeRefusedNothingWaits
    }

    /// The steady reading at which `advance` has something to do with nothing else happening, or `nil`. The countdown
    /// is not among them: it is drawn from the prompt's own deadline.
    public var nextMoment: Int64? {
        switch state {
        case .closed: nil
        case let .hold(drawn): drawn.nextMoment
        case let .notice(_, until): until
        }
    }

    /// Whether something came that has to be on the screen before a second starts. The window draws, and says so
    /// (`drew`).
    public var awaitsDrawing: Bool {
        drawn?.awaitsDrawing ?? false
    }

    private var drawn: DrawnHold? {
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
        let isInSight = queue.sight == .inSight
        // The next hold comes at once, and what became of the last one is not said on it: it would read as this one's.
        guard var drawn, drawn.prompt.hold == prompt.hold else {
            let wasClosed = state == .closed
            state = .hold(DrawnHold(prompt, isInSight: isInSight, at: now))
            return wasClosed ? .show : .redraw
        }
        let before = drawn
        drawn.follow(prompt, isInSight: isInSight, at: now)
        guard drawn != before else { return nil }
        state = .hold(drawn)
        return .redraw
    }

    /// Takes in that the window has drawn what the panel holds. Each second that waited for it starts now.
    mutating func drew(at now: Int64) {
        guard var drawn, drawn.awaitsDrawing else { return }
        drawn.drew(at: now)
        state = .hold(drawn)
    }

    /// Takes in that the words of the hold were made anew and say something else, though the prompt is as it was: its
    /// actor has exited, or what the policy is compiled with has changed. The answers that allow wait again.
    mutating func reworded(at now: Int64) {
        guard var drawn else { return }
        drawn.change(at: now)
        state = .hold(drawn)
    }

    /// Takes in the time alone: a notice that has stood long enough goes, and so does the line that an answer is held
    /// back.
    mutating func advance(to now: Int64) -> Change? {
        switch state {
        case .closed:
            return nil
        case var .hold(drawn):
            let line = heldBack
            drawn.advance(to: now)
            state = .hold(drawn)
            return heldBack == line ? nil : .redraw
        case let .notice(notice, until):
            guard now >= until else { return nil }
            if notice == owed {
                owed = nil
            }
            state = .closed
            return .close
        }
    }

    /// Takes in that the panel moved, or that the displays changed under it (`HoldSight`). The answers that allow wait
    /// again, and a line says so.
    mutating func moved(at now: Int64) -> Change? {
        guard var drawn else { return nil }
        let line = heldBack
        drawn.disturb(at: now)
        state = .hold(drawn)
        return heldBack == line ? nil : .redraw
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
                drawn.late = .late(end.ending, answered)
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
        state = .notice(notice, until: now.addingCapped(time))
    }
}

// MARK: What the person does

public extension HoldPanel {
    /// Takes a click on an answer, and gives the answer to carry out, or `nil` for a click that does not count.
    ///
    /// After one that counts, the window draws the panel again, since the lines about an earlier answer go. `answered`
    /// takes in what came of it.
    ///
    /// - Parameters:
    ///   - choice: What the control answers.
    ///   - target: What the step for the scope names (`HoldText.ScopeStep.target`). An Add to scope does not count
    ///     without it, and no other answer has one.
    ///   - hold: The hold the control was drawn for (`HoldText.hold`).
    ///   - click: The reading at which the click was made.
    ///   - now: The moment. The deadline is judged by it: a hold that is over is answered by no click.
    mutating func press(
        _ choice: HoldChoice,
        adding target: AnswerTarget? = nil,
        on hold: HoldID,
        made click: Int64,
        at now: Int64
    ) -> PromptAnswer? {
        guard var drawn = still(hold, at: click), !isAnswerOut, drawn.answered == nil,
              drawn.prompt.choices.contains(choice), drawn.isAddingToScope == (choice == .addToScope),
              (target != nil) == (choice == .addToScope), now < drawn.prompt.deadline,
              choice == .keepStopped || drawn.isSettled(at: click)
        else { return nil }
        drawn.answer(choice)
        state = .hold(drawn)
        isAnswerOut = true
        return PromptAnswer(prompt: drawn.prompt, choice: choice, adding: target)
    }

    /// Takes a click on the pause, made at a reading, and gives whom to pause, or `nil` for a click that does not
    /// count. It is no answer to the hold: a pause ends it, and the queue says so.
    func pressPause(on hold: HoldID, made click: Int64) -> ActorRef? {
        still(hold, at: click)?.prompt.owner
    }

    /// Takes a click on "Add to scope…" or on "Back": the step opens in place of the answers, or closes. What comes
    /// under the pointer then waits its second, so that a double click answers nothing.
    mutating func setAddingToScope(_ isAdding: Bool, on hold: HoldID) -> Change? {
        guard var drawn, drawn.prompt.hold == hold, drawn.answered == nil, drawn.isAddingToScope != isAdding,
              !isAdding || drawn.prompt.choices.contains(.addToScope)
        else { return nil }
        drawn.setAddingToScope(isAdding)
        state = .hold(drawn)
        return .redraw
    }

    /// Takes in what came of an answer. The hold it was for may have gone from the panel by then.
    ///
    /// Where nothing was added because the step had named something else, the step stands to be read again. The window
    /// makes its words with the compiler the answer was to be carried out with (`HoldAnswering`).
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
        let followed = follow(queue, ends: outcome.ends, at: now)
        let relined = lineChanged(from: line)
        guard var drawn, drawn.prompt.hold == answer.prompt.hold, outcome.mayAnswerAgain else {
            return followed ?? relined
        }
        drawn.askAgain(outcome.setback)
        state = .hold(drawn)
        return .redraw
    }

    /// Takes in that a change which could not be taken back has been since, everywhere. The line about it goes from a
    /// hold. A notice that stands already stands its time.
    mutating func undone() -> Change? {
        let line = refusal
        owed = nil
        return lineChanged(from: line)
    }

    /// Where the line about the last answer is another than it was, or gone, the answers that allow wait again.
    private mutating func lineChanged(from line: HoldNotice?) -> Change? {
        guard refusal != line else { return nil }
        if var drawn {
            drawn.changeLine()
            state = .hold(drawn)
        }
        return .redraw
    }

    /// The hold a control was drawn for, if it is still the one on screen and had stood long enough at a click.
    private func still(_ hold: HoldID, at click: Int64) -> DrawnHold? {
        guard let drawn, drawn.prompt.hold == hold, drawn.isStill(at: click) else { return nil }
        return drawn
    }
}

private extension HoldAnswering.Outcome {
    /// The holds that ended by the time of the reply, if one came.
    var ends: [HoldEnd] {
        switch self {
        case .refused, .mustReadAgain: []
        case let .replied(reply): reply.ends
        }
    }

    /// Whether the hold still waits, so that the person can answer it again. One that does not wait has ended, and its
    /// end is on its way to the panel.
    var mayAnswerAgain: Bool {
        switch self {
        case .refused, .mustReadAgain: true
        case let .replied(reply): reply.result == .choiceNotOffered || reply.result == .grantDoesNotFit
        }
    }

    /// Whether an answer led to a whole policy being stored and sent, whatever became of its own change. An answer that
    /// lasts did where a reply came, since it changes the policy before the hold is answered.
    func sentPolicy(for choice: HoldChoice) -> Bool {
        switch (self, choice) {
        case (.refused, _), (.mustReadAgain, _), (_, .keepStopped), (_, .allowOnce): false
        case (.replied, .allowForSession), (.replied, .addToScope): true
        }
    }

    /// What the person is told as they are asked again, or `nil` where the prompt's own words say it: its flows had
    /// closed.
    var setback: DrawnHold.Setback? {
        switch self {
        case .refused: .changeRefused
        case .mustReadAgain: .stepChanged
        case let .replied(reply): reply.result == .grantDoesNotFit ? .changeRefused : nil
        }
    }
}
