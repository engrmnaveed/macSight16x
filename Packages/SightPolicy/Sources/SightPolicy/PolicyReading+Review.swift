// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore

/// What a policy says of the actions on review items (policy-engine §9).
extension PolicyReading {
    /// Whether the policy gives a flow the verdict an action names or, if not, what stands in the way.
    ///
    /// Stop is judged in the mode as it is: an entry in Never stops nothing in Watch. There what lets a flow through is
    /// judged as in Guard, since in Watch everything passes whatever the policy says.
    func standing(of action: ReviewAction, for flow: Flow) -> ReviewStanding {
        switch action {
        case .stop:
            return standingOfStop(for: flow)
        case .addToScope:
            return standingOfPass(for: flow, withGrants: false).standing
        case .allowForSession, .allowForOneHour:
            // What passes for good needs no grant.
            guard standingOfPass(for: flow, withGrants: false).standing != .inEffect else { return .inEffect }
            let (standing, source) = standingOfPass(for: flow, withGrants: true)
            if action == .allowForSession, standing == .inEffect, !source.isGrantForSession {
                return .open
            }
            return standing
        }
    }

    /// The same, for an item's flow as the next one would be judged. Nothing is in effect where its place was not kept.
    func standing(of action: ReviewAction, for item: ReviewItem) -> ReviewStanding {
        guard let destination = item.record.place.destination else { return .open }
        return standing(of: action, for: flow(item.record.actor, to: destination))
    }

    /// Whether the policy gives an item's flow the verdict an action names for good: not by a grant, which ends.
    func isLasting(_ action: ReviewAction, for item: ReviewItem) -> Bool {
        standing(of: action == .stop ? .stop : .addToScope, for: item) == .inEffect
    }

    /// Only a Stop rule or Never counts. A stop by the mode or by a scope's setting ends when the person changes that,
    /// and one by another project's scope once it is known that the flow is not of that project.
    private func standingOfStop(for flow: Flow) -> ReviewStanding {
        let own = answer(for: flow.own, flow.destination, in: policy.mode, withGrants: true)
        return switch own.source {
        case let .rule(id): own.verdict == .stop ? .inEffect : .overruled(.rule(id))
        case .list(.never): own.isOtherScopes ? .open : .inEffect
        case .watch: .overruled(.watch)
        case .grant, .list, .nothing: .open
        }
    }

    private func standingOfPass(
        for flow: Flow,
        withGrants: Bool
    ) -> (standing: ReviewStanding, source: Source) {
        let mode: Mode = policy.mode == .watch ? .guard : policy.mode
        let own = answer(for: flow.own, flow.destination, in: mode, withGrants: withGrants)
        guard own.verdict == .pass else {
            return (own.isOtherScopes ? .overruled(.otherScope) : Self.obstacle(own.source), own.source)
        }
        // An agent held to a scope does not widen its reach by starting another agent (`docs/decisions.md` #50 e). Of
        // several that refuse, the strictest is named, the nearest of equals.
        var barrier: (root: SessionRoot, verdict: Verdict)?
        for member in flow.around {
            let verdict = own.isSessionsOwn
                ? isStopped(byRuleNaming: member, flow.destination) ? .stop : .pass
                : answer(for: member, flow.destination, in: mode, withGrants: withGrants).verdict
            if let root = member.root, verdict.isStricter(than: barrier?.verdict ?? .pass) {
                barrier = (root, verdict)
            }
        }
        return (barrier.map { .overruled(.enclosingSession($0.root)) } ?? .inEffect, own.source)
    }

    private static func obstacle(_ source: Source) -> ReviewStanding {
        switch source {
        case let .rule(id): .overruled(.rule(id))
        case let .list(list): .overruled(.list(list))
        case .grant, .watch, .nothing: .open
        }
    }

    // MARK: Trying an action

    /// What an action on one item can do now.
    struct Choices: Equatable {
        /// The actions that would give its flow the verdict they name, and do not do so already.
        var offers: [ReviewAction] = []
        /// What overrules each of the others that would change the policy to no use.
        var overruled: [ReviewAction: ReviewOverruler] = [:]
        /// The live grants that Stop would end.
        var ends: [Grant] = []
    }

    /// Finds what the person can do about an item by trying each action on the policy.
    func choices(for item: ReviewItem) -> Choices {
        var choices = Choices()
        guard let destination = item.record.place.destination else { return choices }
        let flow = flow(item.record.actor, to: destination)
        for action in ReviewAction.allCases {
            // The identifier of what is tried is never kept.
            guard let change = item.change(action, context, newID: { UUIDWords.zero }),
                  standing(of: action, for: flow) != .inEffect
            else { continue }
            var tried = self
            let edits = tried.make(change, by: action, for: item)
            switch tried.standing(of: action, for: flow) {
            case .inEffect:
                choices.offers.append(action)
                if action == .stop {
                    choices.ends = edits.liveGrantsEnded(at: context.moment)
                }
            case let .overruled(overruler): choices.overruled[action] = overruler
            case .open: break
            }
        }
        return choices
    }

    /// Makes an action's change for an item, and says what it did. Stop ends the grants that would let the item's flow
    /// through, since they are read before any scope.
    mutating func make(_ change: PolicyChange, by action: ReviewAction, for item: ReviewItem) -> [PolicyEdit] {
        var edits = policy.make(change)
        if action == .stop, case let .addition(addition) = change {
            let stopped = policy
            edits += policy.endGrants {
                context.reaches(addition, $0, in: stopped) && item.isReached(by: $0, in: context)
            }
        }
        return edits
    }
}

private extension PolicyReading.Source {
    var isGrantForSession: Bool {
        guard case let .grant(subject) = self, case .session = subject.kind else { return false }
        return true
    }
}

extension [PolicyEdit] {
    /// The grants these ended that still let something through, the first given first.
    func liveGrantsEnded(at moment: PolicyTime) -> [Grant] {
        let ended: [Grant] = compactMap { edit in
            guard case let .ended(grant, _) = edit, grant.isLive(at: moment) else { return nil }
            return grant
        }
        return ended.sorted { ($0.issued, $0.id.rawValue.uuidString) < ($1.issued, $1.id.rawValue.uuidString) }
    }
}
