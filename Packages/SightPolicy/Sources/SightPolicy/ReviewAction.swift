// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore

/// What the person can do about review items, for next time (policy-engine §9, `docs/decisions.md` #51 d).
public enum ReviewAction: String, Sendable, Codable, Hashable, CaseIterable {
    /// Put the destination in the actor's May reach list for the project.
    case addToScope
    /// Let the session reach the destination until it ends.
    case allowForSession
    /// Let the actor reach the destination for an hour.
    case allowForOneHour
    /// Put the destination in the actor's Never list for the project, and end the grants that let it through there.
    case stop
}

extension ReviewItem {
    /// How long "Allow for one hour" lasts, in microseconds.
    static let oneHour: Int64 = 60 * 60 * PolicyTime.microsecondsPerSecond

    /// Whose flows the item is about and where they went, as the next one would be judged. `nil` if where was not kept.
    func reach(in context: ReviewContext) -> HoldReach? {
        record.place.destination.map {
            HoldReach(actor: context.current(record.actor), destination: $0, reason: record.reason)
        }
    }

    /// The change an action makes for this item, or `nil` if the policy cannot say it and nothing wider: a program or a
    /// host it cannot name, a port of this Mac for a grant, or a session that has ended. Whether the change would do
    /// what the action says is for the policy to answer (`PolicyReading`).
    func change(_ action: ReviewAction, _ context: ReviewContext, newID: () -> UUID) -> PolicyChange? {
        guard let reach = reach(in: context) else { return nil }
        switch action {
        case .addToScope:
            return addition(to: .mayReach, reach, context, newID)
        case .stop:
            return addition(to: .never, reach, context, newID)
        case .allowForSession:
            guard let root = reach.session?.root, context.session(root) != nil,
                  let destination = reach.target.grantDestination
            else { return nil }
            let id = GrantID(rawValue: newID())
            return (try? Grant.forSession(id: id, root: root, destination: destination, issued: context.moment))
                .map(PolicyChange.grant)
        case .allowForOneHour:
            guard let owner = reach.owner, let destination = reach.target.grantDestination else { return nil }
            let grant = try? Grant(
                id: GrantID(rawValue: newID()), subject: .actor(owner), destination: destination, kind: .untilTime,
                issued: context.moment, expires: context.moment.adding(microseconds: Self.oneHour)
            )
            return grant.map(PolicyChange.grant)
        }
    }

    /// The entry the line's words name: the service where it shows one, else the host or the address.
    private func addition(
        to list: ScopeList,
        _ reach: HoldReach,
        _ context: ReviewContext,
        _ newID: () -> UUID
    ) -> PolicyChange? {
        guard let owner = reach.owner, let entry = reach.target.entry(with: context.compiler) else { return nil }
        return .addition(ScopeAddition(
            owner: owner,
            project: reach.project,
            list: list,
            entry: entry,
            newScope: ScopeID(rawValue: newID()),
            startingFrom: context.preset(of: owner) ?? .custom
        ))
    }

    /// The change as the filter's memory of Keep stopped knows it: by the host and not by its service, and also for the
    /// project the flow was held in, if the session's was learned since.
    func asRemembered(_ change: PolicyChange) -> [PolicyChange] {
        guard case let .addition(addition) = change, let held = record.reach, let entry = held.target.entry else {
            return [change]
        }
        let projects = held.project == addition.project ? [addition.project] : [addition.project, held.project]
        return projects.map { project in
            .addition(ScopeAddition(
                owner: addition.owner,
                project: project,
                list: addition.list,
                entry: entry,
                newScope: addition.newScope,
                startingFrom: addition.startingFrom
            ))
        }
    }

    /// Whether a grant's destination is this item's, or another host of the service its line shows. A Never entry
    /// stands against such a grant only once the grant has ended, since grants are read first.
    func isReached(by grant: Grant, in context: ReviewContext) -> Bool {
        guard let destination = record.place.destination else { return false }
        if grant.matches(destination) {
            return true
        }
        let compiler = context.compiler
        guard case let .host(name) = grant.destination, let service = record.reach?.target.service(with: compiler),
              let match = compiler.classes.match(name.host)
        else { return false }
        return match.service.key == service && !match.isShared
    }
}
