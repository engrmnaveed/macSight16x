// SPDX-License-Identifier: Apache-2.0

import SightCore

/// One change an answer to a hold, or an action in review, makes to the policy.
public enum PolicyChange: Sendable, Hashable, Codable {
    /// A grant is given.
    case grant(Grant)
    /// An entry joins a list of an actor's scope for a project.
    case addition(ScopeAddition)
}

/// One entry added to one list of an actor's scope for a project.
///
/// When the actor has no scope of its own for the project, it gets one: a copy of the scope in effect there, with the
/// entry added, so that nothing else changes for that project and nothing at all for any other. From then on the
/// project has its own scope, which does not follow later changes to the actor's default one.
public struct ScopeAddition: Sendable, Hashable, Codable {
    /// The actor whose scope it is.
    public let owner: ActorRef

    /// The project the scope is for, or `nil` for the actor's default scope.
    public let project: ProjectID?

    /// The list.
    public let list: ScopeList

    /// The entry.
    public let entry: ScopeEntry

    /// The identifier a scope made for it gets.
    public let newScope: ScopeID

    /// The preset an actor with no scope at all starts on: the registry's for an agent or bot, else Custom, under
    /// which the score decides. For an agent that is as before. An app or macOS with no scope passes, so its first
    /// scope is what has it scored from then on.
    public let startingFrom: PresetKey

    /// Makes an addition.
    public init(
        owner: ActorRef,
        project: ProjectID?,
        list: ScopeList,
        entry: ScopeEntry,
        newScope: ScopeID,
        startingFrom: PresetKey
    ) {
        self.owner = owner
        self.project = project
        self.list = list
        self.entry = entry
        self.newScope = newScope
        self.startingFrom = startingFrom
    }
}

public extension Policy {
    /// The policy with a change made, and its generation raised if that changed anything. A grant or an entry that is
    /// there already is not added again. A grant that is added takes the place of those that had run out when it was
    /// issued, so that they do not pile up.
    ///
    /// This policy stays as it is. The caller admits the changed one (`PolicyCompiler.admit(_:changedFrom:)`), compiles
    /// it, stores it and sends its table, and only then answers the hold. If it is refused at either of the first two
    /// steps, the policy in force is still this one and the hold still waits.
    func applying(_ change: PolicyChange) -> Policy {
        var policy = self
        let changed = switch change {
        case let .grant(grant): policy.add(grant)
        case let .addition(addition): policy.add(addition)
        }
        if changed {
            policy.generation &+= 1
        }
        return policy
    }

    private mutating func add(_ grant: Grant) -> Bool {
        guard !grants.contains(grant) else { return false }
        grants.removeAll { $0.expires <= grant.issued }
        grants.append(grant)
        return true
    }

    private mutating func add(_ addition: ScopeAddition) -> Bool {
        if let index = scopes.firstIndex(where: { $0.owner == addition.owner && $0.project == addition.project }) {
            guard !scopes[index].entries(addition.list).contains(addition.entry) else { return false }
            scopes[index].append(addition.entry, to: addition.list)
            return true
        }
        let inEffect = scopes.first { $0.owner == addition.owner && $0.project == nil }
            ?? Preset.named(addition.startingFrom).scope(id: addition.newScope, owner: addition.owner, project: nil)
        guard !inEffect.entries(addition.list).contains(addition.entry) else { return false }
        var scope = inEffect
        scope.id = addition.newScope
        scope.project = addition.project
        scope.append(addition.entry, to: addition.list)
        scopes.append(scope)
        return true
    }
}

private extension Scope {
    mutating func append(_ entry: ScopeEntry, to list: ScopeList) {
        switch list {
        case .never: never.append(entry)
        case .alwaysAsk: alwaysAsk.append(entry)
        case .mayReach: mayReach.append(entry)
        }
    }
}
