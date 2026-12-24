// SPDX-License-Identifier: Apache-2.0

@testable import SightPolicy

/// Whose word lets a flow through, read plainly: policy-engine §6, "Keep stopped covers retries".
extension TableReference {
    /// The decision where the flow's own session is the one to name. `own` is what the first of `members`, the flow's
    /// own, is given.
    func decision(_ members: [Member], given own: Turn, _ asked: Asked) -> Decision {
        Decision(
            own.finding,
            isPersonsWord: isPersonsWord(members, given: own, asked),
            isHoldGranted: isHoldGranted(members[0], asked)
        )
    }

    /// Whether a live grant answered a Hold rule that only may fit, before the first rule that decides. The flow would
    /// be held without the grant, whatever the person said of it elsewhere.
    private func isHoldGranted(_ member: Member, _ asked: Asked) -> Bool {
        guard asked.mode != .watch, grantTurn(member, asked) != nil else { return false }
        let turns = table.rules.enumerated().compactMap { turn($0, $1, member, asked.destination) }
        return turns.prefix(while: \.isFloor).contains { $0.finding.verdict == .hold }
    }

    /// Whether the person's own word surely lets a flow through, where its own session is the one to name. `own` is
    /// what the first of `members`, the flow's own, is given.
    ///
    /// It does where, under each scope that one may be held to, the first step that decides is a rule's or a May reach
    /// entry's, and no session around it is held to more than those steps give. A step that only may fit decides
    /// nothing. An entry in macOS's scope says nothing sure of a flow that may not be macOS's. Beside a rule or a grant
    /// that names the session itself, nothing but a stop is left of what is around it.
    private func isPersonsWord(_ members: [Member], given own: Turn, _ asked: Asked) -> Bool {
        guard asked.mode != .watch else { return true }
        let steps = scopes(members[0]).map { scope in
            (ruleTurns(members[0], asked) + laterTurns(members[0], scope, asked)).first { !$0.isFloor }!.finding
        }
        guard steps.allSatisfy({ $0.reason == .rule || $0.reason == .inScope && !members[0].isDoubtful }) else {
            return false
        }
        let most = steps.map(\.verdict.rank).max()!
        return own.isSessionsOwn || members.dropFirst().allSatisfy { answer($0, asked).finding.verdict.rank <= most }
    }
}
