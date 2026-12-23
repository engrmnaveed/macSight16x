// SPDX-License-Identifier: Apache-2.0

@testable import SightPolicy

/// Whose word lets a flow through, read plainly: policy-engine §6, "Keep stopped covers retries".
extension TableReference {
    /// Whether the person's own word surely lets a flow of this member's through. It does where, under each scope the
    /// member may be held to, the first step that decides is a rule's or a May reach entry's. A step that only may fit
    /// decides nothing. An entry in macOS's scope says nothing sure of a flow that may not be macOS's.
    func isPersonsWord(_ member: Member, _ asked: Asked) -> Bool {
        guard asked.mode != .watch else { return true }
        return scopes(member).allSatisfy { scope in
            let turns = ruleTurns(member, asked) + laterTurns(member, scope, asked)
            return switch turns.first(where: { !$0.isFloor })?.finding.reason {
            case .rule: true
            case .inScope: !member.isDoubtful
            default: false
            }
        }
    }
}
