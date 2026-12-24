// SPDX-License-Identifier: Apache-2.0

/// The one exception to "first match wins" (policy-engine §2): a match that is only a floor never ends evaluation, and
/// the result is the stricter of every floor met and the answer or, of two Holds, the one the person asked for
/// (`Finding.outweighs(_:)`).
///
/// `MatchUse` says how a match counts. This is the only place that keeps a floor or combines one with an answer, so
/// that no step can take a floor for an answer.
struct FloorRule {
    /// The strictest floor met so far, the first of equals.
    private var floor: Finding?

    /// Whether a live grant answered a Hold that would have been a floor.
    private(set) var isHoldGranted = false

    /// Takes a match. One that decides gives the answer, never below a floor met before it; one that is a floor is
    /// kept, and gives nothing.
    mutating func meet(_ finding: Finding, as use: MatchUse) -> Finding? {
        switch use {
        case .decides:
            return settle(finding)
        case .floor:
            keep(finding)
            return nil
        }
    }

    /// Takes a match that is a floor.
    mutating func keep(_ finding: Finding) {
        if floor.map({ finding.verdict.isStricter(than: $0.verdict) }) ?? true {
            floor = finding
        }
    }

    /// Takes a Hold rule's match that is a floor. A live grant answers it, so it holds nothing then, and that is noted.
    mutating func keep(hold finding: Finding, isGranted: Bool) {
        if isGranted {
            isHoldGranted = true
        } else {
            keep(finding)
        }
    }

    /// The result, once `answer` is what the evaluation gives: the strictest floor, if it outweighs the answer, else
    /// the answer.
    func settle(_ answer: Finding) -> Finding {
        guard let floor, floor.outweighs(answer) else { return answer }
        return floor
    }
}
