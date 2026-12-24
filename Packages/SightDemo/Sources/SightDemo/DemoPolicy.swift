// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
import SightNet
import SightPolicy

/// The sample day's policy: Guard, a scope for each agent and the bot, what each had already reached, and what was
/// decided about each connection (M3-04).
///
/// The policy is a real one, admitted as the app admits one, and it compiles into the table the filter reads. The
/// decisions are stated as data: demo mode runs no evaluator, and the tests hold them to what the evaluator gives, to
/// the scopes, to the timeline's records and to the copy guide. It reads nothing of the Mac, no clock and no file: all
/// it holds comes from the sample tables and from the knowledge base `activity` was made with.
public struct DemoPolicy: Sendable {
    /// The policy in force the whole of the sample day.
    public let admitted: AdmittedPolicy

    /// Each scope, by the actor it belongs to.
    private let scopes: [ActorID: Scope]
    private let reached: DemoReached
    private let usualUpload: [ActorRef: UInt64]
    private let expansion: DemoExpansion
    private let decisions: DemoDecisions

    /// Makes the sample day's policy, or refuses sample tables that are broken. `activity` must be made of `scenario`.
    public init(scenario: DemoScenario, activity: DemoActivity) throws(DemoPolicyRefusal) {
        let records = activity.inputs(through: scenario.now).compactMap { input in
            if case let .connection(record) = input {
                record
            } else {
                nil
            }
        }
        let table = try DemoScopes(scenario: scenario, records: records)
        do {
            admitted = try AdmittedPolicy(Policy(
                generation: 1,
                mode: .guard,
                scopes: table.scopes.map(\.scope),
                rules: [],
                grants: [],
                paused: .none,
                settings: .standard
            ))
        } catch {
            throw .policy(error)
        }
        scopes = Dictionary(table.scopes.map { ($0.actor, $0.scope) }, uniquingKeysWith: { first, _ in first })
        reached = DemoReached(records: records, owners: table.owners, earlier: table.earlier)
        usualUpload = table.usualUpload
        expansion = DemoExpansion(knowledgeBase: activity.knowledgeBase)
        decisions = try DemoDecisions(
            records: records,
            origins: scenario.connectionOrigins,
            kinds: activity.attribution.kinds,
            reads: activity.sensitiveReads(through: scenario.now),
            scopes: scopes
        )
    }

    /// The scope of a sample actor, or `nil` for one that has none: an app, macOS and the possible agent.
    public func scope(of actor: ActorID) -> Scope? {
        scopes[actor]
    }

    /// What each actor and this Mac had reached before a moment: the history a connection that starts then is judged
    /// with.
    public func history(before moment: Date) -> DestinationHistory {
        reached.history(before: moment, usualUpload: usualUpload)
    }

    /// How many services a scope allows its agent, as the screens count them ("11 services allowed"): those it had
    /// reached before `moment` that pass as in scope, this Mac left out (`docs/engineering/views.md` §14.6).
    public func servicesAllowed(by scope: Scope, before moment: Date) -> Int {
        reached.places(of: scope.owner, before: moment).count { place in
            scope.use(.never, for: place.flow, expansion: expansion) == nil
                && scope.use(.alwaysAsk, for: place.flow, expansion: expansion) == nil
                && scope.use(.mayReach, for: place.flow, expansion: expansion) == .decides
        }
    }

    /// What the policy had decided about a connection by `moment`, its hold's answer included, or `nil` for one that
    /// had not been seen by then or is not in the sample day.
    public func decision(of connection: ConnectionID, through moment: Date) -> DecisionFacts? {
        decisions.decision(of: connection, through: moment)
    }
}
