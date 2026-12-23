// SPDX-License-Identifier: Apache-2.0

@testable import SightPolicy

/// Whose word lets a flow through, read plainly: policy-engine §6, "Keep stopped covers retries".
extension TableReference {
    /// Whether the person's own word surely lets a flow through, where its own session is the one to name. `own` is
    /// what the first of `members`, the flow's own, is given.
    ///
    /// It does where, under each scope that one may be held to, the first step that decides is a rule's or a May reach
    /// entry's, and no session around it is held to more than those steps give. A step that only may fit decides
    /// nothing. An entry in macOS's scope says nothing sure of a flow that may not be macOS's. Beside a rule or a grant
    /// that names the session itself, nothing but a stop is left of what is around it.
    func isPersonsWord(_ members: [Member], given own: Turn, _ asked: Asked) -> Bool {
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
