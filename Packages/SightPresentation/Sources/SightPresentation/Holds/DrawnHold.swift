// SPDX-License-Identifier: Apache-2.0

import SightExplain
import SightPolicy

/// The hold on the panel (`HoldPanel`), and since when it has stood as it is drawn.
///
/// Two clocks, for two kinds of change:
/// - `still` starts again with what Sight itself puts there: the hold is first drawn where it can be seen, and the step
///   for the scope opens or closes. Every control waits its second from it.
/// - `settled` starts again with whatever a program can do, as often as it likes: any change of the prompt, which the
///   one that is held causes by opening and closing connections, and a move or a covering of the panel, which any may.
///   Only the answers that allow wait their second from it, or a program could keep the person from ever stopping it.
///
/// Neither runs before what started it is on the screen: it stands still until the window says that it drew (`drew`).
struct DrawnHold: Sendable, Equatable {
    /// How long changes must have followed each other before a line says so: three seconds.
    static let busyAfter: Int64 = 3 * PolicyTime.microsecondsPerSecond

    /// How long nothing must change for them to be over: two seconds, the one in which the answers that allow wait and
    /// one more to click in.
    static let calmAfter: Int64 = HoldPanel.settlesAfter + PolicyTime.microsecondsPerSecond

    /// What went wrong with the last answer, where the person can answer again.
    enum Setback: Sendable, Equatable {
        /// The change to the policy that the answer needs was not made.
        case changeRefused
        /// What the step for the scope named is not what an entry would be for now.
        case stepChanged
    }

    private(set) var prompt: HoldPrompt
    private(set) var isInSight: Bool
    /// Whether it could be seen at any time since it came.
    private var wasInSight: Bool

    /// Since when every control has stood where Sight put it, or `nil` until that is drawn.
    private var still: Int64?
    /// Since when nothing on the hold has changed, and the panel has stood in sight where it is, or `nil` until that is
    /// drawn.
    private var settled: Int64?
    /// When the panel last moved or came back in sight, while a line says so.
    private var disturbed: Int64?

    /// The first and the last of the changes that follow each other, the first drawing included.
    private var firstChange: Int64
    private var lastChange: Int64
    /// Whether they have gone on so long that a line says why no answer allows.
    private(set) var isBusy = false

    private(set) var isAddingToScope = false
    /// What the person answered, unless that could not be carried out and they may answer again.
    private(set) var answered: HoldChoice?
    private(set) var setback: Setback?
    /// What there will be to say if the answer that is out was not taken: the queue has ended the hold meanwhile.
    var late: HoldNotice?

    init(_ prompt: HoldPrompt, isInSight: Bool, at now: Int64) {
        self.prompt = prompt
        self.isInSight = isInSight
        wasInSight = isInSight
        firstChange = now
        lastChange = now
    }

    /// Whether something waits to be drawn before a second starts.
    var awaitsDrawing: Bool {
        still == nil || settled == nil
    }

    /// Whether every control had stood its second when a click was made.
    func isStill(at click: Int64) -> Bool {
        Self.hasStood(since: still, at: click)
    }

    /// Whether everything on the hold had stood its second in sight when a click was made.
    func isSettled(at click: Int64) -> Bool {
        isInSight && Self.hasStood(since: settled, at: click)
    }

    private static func hasStood(since start: Int64?, at click: Int64) -> Bool {
        start.map { click.since($0) >= HoldPanel.settlesAfter } ?? false
    }

    /// Whether a line says that the panel moved or was out of sight.
    var isDisturbed: Bool {
        disturbed != nil
    }

    /// When a line about the changes, or about a move, goes with nothing else happening, or `nil`.
    var nextMoment: Int64? {
        [busyUntil, disturbedUntil].compactMap(\.self).min()
    }

    private var busyUntil: Int64? {
        isBusy ? lastChange.addingCapped(Self.calmAfter) : nil
    }

    private var disturbedUntil: Int64? {
        disturbed?.addingCapped(Self.calmAfter)
    }

    /// Whether an answer is offered that waits for the changes to stop.
    var offersToAllow: Bool {
        prompt.choices.contains { $0 != .keepStopped }
    }

    // MARK: What happens to it

    /// The hold is on the screen as it stands. Each second that waited for that starts.
    mutating func drew(at now: Int64) {
        still = still ?? now
        settled = settled ?? now
    }

    /// Takes in the prompt as it stands. Any difference counts, one that lets less go included: a line or an answer
    /// that goes can move another under the pointer. One that comes with the prompt going out of sight or back is this
    /// Mac's, a new deadline, and says nothing of a program that keeps changing it.
    mutating func follow(_ new: HoldPrompt, isInSight isSeen: Bool, at now: Int64) {
        if new != prompt {
            prompt = new
            settled = nil
            if isSeen == isInSight {
                change(at: now)
            }
        }
        if isSeen, !isInSight {
            if wasInSight {
                disturb(at: now)
            } else {
                // The first time it can be seen is its first drawing.
                wasInSight = true
                still = nil
                settled = nil
            }
        }
        isInSight = isSeen
    }

    /// Something that is read before an answer changed.
    mutating func change(at now: Int64) {
        settled = nil
        if now.since(lastChange) >= Self.calmAfter {
            firstChange = now
            isBusy = false
        }
        lastChange = now
        isBusy = isBusy || now.since(firstChange) >= Self.busyAfter
    }

    /// Takes in the time alone: a line about the changes, or about a move, goes.
    mutating func advance(to now: Int64) {
        if let busyUntil, now >= busyUntil {
            isBusy = false
        }
        if let disturbedUntil, now >= disturbedUntil {
            disturbed = nil
        }
    }

    /// The panel moved, or came back in sight.
    mutating func disturb(at now: Int64) {
        settled = nil
        disturbed = now
    }

    /// The line about the last answer came or went. The person did not make the prompt busy, so it counts for nothing
    /// else.
    mutating func changeLine() {
        settled = nil
    }

    // MARK: What the person does

    mutating func setAddingToScope(_ isAdding: Bool) {
        isAddingToScope = isAdding
        still = nil
        if setback == .stepChanged {
            setback = nil
        }
    }

    mutating func answer(_ choice: HoldChoice) {
        answered = choice
        setback = nil
    }

    /// The last answer came to nothing, and the person may give another.
    mutating func askAgain(_ setback: Setback?) {
        answered = nil
        self.setback = setback
        settled = nil
        guard isAddingToScope else { return }
        // The step's words are new, or the line speaks of the answers, which take the step's place again.
        isAddingToScope = setback == .stepChanged
        still = nil
    }
}

/// Steady readings (`HoldMoment.steady`), in microseconds.
extension Int64 {
    /// How long ago an earlier reading was, no longer than the longest there is.
    func since(_ start: Int64) -> Int64 {
        let passed = subtractingReportingOverflow(start)
        guard passed.overflow else { return passed.partialValue }
        return self > start ? .max : .min
    }

    /// A later reading, no later than the last there is.
    func addingCapped(_ time: Int64) -> Int64 {
        let later = addingReportingOverflow(time)
        return later.overflow ? .max : later.partialValue
    }
}
