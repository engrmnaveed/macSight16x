// SPDX-License-Identifier: Apache-2.0

import SightCore

extension Policy {
    /// Refuses repeated identifiers, two scopes for one actor and project, and a project scope with no agent: what the
    /// policy alone shows to be wrong. `AdmittedPolicy` asks it where the app saves a policy, and the compiler again.
    func check() throws(CompileRefusal) {
        guard Set(scopes.map(\.id)).count == scopes.count else { throw .repeatedScopeID }
        guard Set(rules.map(\.id)).count == rules.count else { throw .repeatedRuleID }
        guard Set(grants.map(\.id)).count == grants.count else { throw .repeatedGrantID }
        var places: Set<ScopePlace> = []
        for scope in scopes {
            guard scope.project == nil || scope.owner.agent != nil else { throw .projectScopeWithoutAgent }
            guard places.insert(ScopePlace(owner: ActorName(scope.owner), project: scope.project)).inserted else {
                throw .twoScopesForOneActorAndProject
            }
        }
    }

    private struct ScopePlace: Hashable {
        let owner: ActorName
        let project: ProjectID?
    }
}
