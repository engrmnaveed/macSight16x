// SPDX-License-Identifier: Apache-2.0

import SightExplain
import SightPolicy

/// The hold on the panel (`HoldPanel`), and since when it has stood as it is drawn.
///
/// Two clocks, for two kinds of change:
/// - `still` starts again with what only this Mac or the person does: the hold is first drawn, the panel moves, the
///   prompt comes back in sight, the step for the scope opens or closes. Every control waits its second from it.
/// - `settled` starts again with any change of the prompt, which the program that is held can cause by opening and
///   closing connections. Only the answers that allow wait their second from it, or a program could keep the person
///   from ever stopping it.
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

    /// Since when nothing under the pointer has moved.
    private(set) var still: Int64
    /// Since when nothing on the hold has changed.
    private(set) var settled: Int64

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
        still = now
        settled = now
        firstChange = now
        lastChange = now
    }

    /// When the line about the changes goes with nothing else happening, or `nil`.
    var busyUntil: Int64? {
        isBusy ? lastChange.addingCapped(Self.calmAfter) : nil
    }

    /// Whether an answer is offered that waits for the changes to stop.
    var offersToAllow: Bool {
        prompt.choices.contains { $0 != .keepStopped }
    }

    // MARK: What happens to it

    /// Takes in the prompt as it stands. Any difference counts, one that lets less go included: a line or an answer
    /// that goes can move another under the pointer. One that comes with the prompt going out of sight or back is this
    /// Mac's, a new deadline, and says nothing of a program that keeps changing it.
    mutating func follow(_ new: HoldPrompt, isInSight isSeen: Bool, at now: Int64) {
        if new != prompt {
            prompt = new
            settled = now
            if isSeen == isInSight {
                change(at: now)
            }
        }
        if isSeen, !isInSight {
            still = now
        }
        isInSight = isSeen
    }

    /// Something that is read before an answer changed.
    mutating func change(at now: Int64) {
        settled = now
        if now.since(lastChange) >= Self.calmAfter {
            firstChange = now
            isBusy = false
        }
        lastChange = now
        isBusy = isBusy || now.since(firstChange) >= Self.busyAfter
    }

    /// Takes in the time alone, and gives whether the line about the changes went.
    mutating func advance(to now: Int64) -> Bool {
        guard let busyUntil, now >= busyUntil else { return false }
        isBusy = false
        return true
    }

    /// The panel moved.
    mutating func move(at now: Int64) {
        still = now
    }

    /// The line about the last answer came or went. The person did not make the prompt busy, so it counts for nothing
    /// else.
    mutating func changeLine(at now: Int64) {
        settled = now
    }

    // MARK: What the person does

    mutating func setAddingToScope(_ isAdding: Bool, at now: Int64) {
        isAddingToScope = isAdding
        still = now
        if setback == .stepChanged {
            setback = nil
        }
    }

    mutating func answer(_ choice: HoldChoice) {
        answered = choice
        setback = nil
    }

    /// The last answer came to nothing, and the person may give another.
    mutating func askAgain(_ setback: Setback?, at now: Int64) {
        answered = nil
        self.setback = setback
        settled = now
        guard isAddingToScope else { return }
        // The step's words are new, or the line speaks of the answers, which take the step's place again.
        isAddingToScope = setback == .stepChanged
        still = now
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
