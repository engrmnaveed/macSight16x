// SPDX-License-Identifier: Apache-2.0

/// The one exception to "first match wins" (policy-engine §2): a match that is only a floor never ends evaluation, and
/// the result is the stricter of every floor met and the answer.
///
/// `MatchUse` says how a match counts. This is the only place that keeps a floor or combines one with an answer, so
/// that no step can take a floor for an answer.
struct FloorRule {
    /// The strictest floor met so far, the first of equals.
    private var floor: Finding?

    /// Takes a match. One that decides gives the answer, never below a floor met before it; one that is a floor is
    /// kept, and gives nothing.
    mutating func meet(_ finding: Finding, as use: MatchUse) -> Finding? {
        switch use {
        case .decides:
            return settle(finding)
        case .floor:
            if floor.map({ finding.verdict.isStricter(than: $0.verdict) }) ?? true {
                floor = finding
            }
            return nil
        }
    }

    /// The result, once `answer` is what the evaluation gives: the strictest floor, if it is stricter than the answer,
    /// else the answer.
    func settle(_ answer: Finding) -> Finding {
        guard let floor, floor.verdict.isStricter(than: answer.verdict) else { return answer }
        return floor
    }
}
