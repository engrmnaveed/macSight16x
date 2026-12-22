// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore

/// One thing a change did to a policy, with what is needed to take it back.
enum PolicyEdit: Sendable, Equatable {
    /// A grant was given.
    case gave(Grant)
    /// A grant was ended. It stood at this place in the list.
    case ended(Grant, index: Int)
    /// A scope was made: this one, before any entry joined it.
    case made(Scope)
    /// An entry joined a list of a scope.
    case entered(ScopeEntry, ScopeList, ScopeID)
}

extension Policy {
    /// The scope an actor's flows in a project are judged by: the project's own, else the actor's default one, else
    /// none.
    func scope(of owner: ActorRef, in project: ProjectID?) -> Scope? {
        scopes.first { $0.owner == owner && $0.project == project }
            ?? scopes.first { $0.owner == owner && $0.project == nil }
    }

    /// Makes a change and says what it did, or nothing if it was there already.
    mutating func make(_ change: PolicyChange) -> [PolicyEdit] {
        switch change {
        case let .grant(grant): give(grant)
        case let .addition(addition): add(addition)
        }
    }

    private mutating func give(_ grant: Grant) -> [PolicyEdit] {
        guard !grants.contains(grant) else { return [] }
        let over = endGrants { $0.expires <= grant.issued }
        grants.append(grant)
        return over + [.gave(grant)]
    }

    private mutating func add(_ addition: ScopeAddition) -> [PolicyEdit] {
        if let index = scopes.firstIndex(where: { $0.owner == addition.owner && $0.project == addition.project }) {
            guard !scopes[index].entries(addition.list).contains(addition.entry) else { return [] }
            scopes[index].change(addition.list) { $0.append(addition.entry) }
            return [.entered(addition.entry, addition.list, scopes[index].id)]
        }
        let inEffect = scope(of: addition.owner, in: addition.project)
            ?? Preset.named(addition.startingFrom).scope(id: addition.newScope, owner: addition.owner, project: nil)
        guard !inEffect.entries(addition.list).contains(addition.entry) else { return [] }
        var scope = inEffect
        scope.id = addition.newScope
        scope.project = addition.project
        let made = scope
        scope.change(addition.list) { $0.append(addition.entry) }
        scopes.append(scope)
        return [.made(made), .entered(addition.entry, addition.list, made.id)]
    }

    /// Ends the grants `test` accepts and says which they were.
    mutating func endGrants(where test: (Grant) -> Bool) -> [PolicyEdit] {
        var edits: [PolicyEdit] = []
        // From the end, so that taking the edits back in reverse puts each where it stood.
        for index in grants.indices.reversed() where test(grants[index]) {
            edits.append(.ended(grants.remove(at: index), index: index))
        }
        return edits
    }

    /// Takes back edits, last first, leaving whatever else has changed since. With nothing changed since, the policy
    /// says exactly what it said before them.
    ///
    /// A grant for a session that is not `live` is not given back: it ended with its session (`docs/decisions.md`
    /// #74). A scope that was made is thrown away only if nobody has changed it since.
    mutating func takeBack(_ edits: [PolicyEdit], live: Set<SessionRoot>) {
        for edit in edits.reversed() {
            switch edit {
            case let .gave(grant):
                grants.removeAll { $0.id == grant.id }
            case let .ended(grant, index):
                if case let .session(root) = grant.subject.kind, !live.contains(root) {
                    continue
                }
                grants.insert(grant, at: min(index, grants.count))
            case let .made(scope):
                scopes.removeAll { $0 == scope }
            case let .entered(entry, list, id):
                guard let scope = scopes.firstIndex(where: { $0.id == id }) else { continue }
                scopes[scope].change(list) { entries in
                    if let last = entries.lastIndex(of: entry) {
                        entries.remove(at: last)
                    }
                }
            }
        }
    }
}

private extension Scope {
    mutating func change(_ list: ScopeList, _ body: (inout [ScopeEntry]) -> Void) {
        switch list {
        case .never: body(&never)
        case .alwaysAsk: body(&alwaysAsk)
        case .mayReach: body(&mayReach)
        }
    }
}
