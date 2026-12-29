// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightExplain
import SightPolicy

/// The sample scopes (`SampleTables.scopes`) as a policy holds them, with what their rows say of their sessions beside.
struct DemoScopes {
    /// One scope, and whose it is.
    struct Row {
        let actor: ActorID
        /// The session it is for. An actor with two has a scope for each.
        let session: SessionID
        let scope: Scope
        /// How many bytes the session usually uploads to a new service, where that is known.
        let usualUpload: UInt64?
    }

    /// Each scope, in the tables' order.
    private(set) var rows: [Row] = []

    /// The actors a policy can name: each scope's owner, and macOS. An app is named by its signature, and the sample
    /// apps have none. A policy names an agent and none of its sessions, so all of an agent's have one owner.
    private(set) var owners: [ActorID: ActorRef] = [:]

    /// The places each owner had reached before the sample day and not on it, in any session.
    private(set) var earlier: [ActorRef: [DemoPlace]] = [:]

    /// Makes the scopes of the scenario's sessions, which `attribution` says whose they are. `records` are the day's,
    /// which say where each sample service is.
    init(
        scenario: DemoScenario,
        attribution: DemoAttribution,
        records: [ConnectionActivity]
    ) throws(DemoPolicyRefusal) {
        for actor in scenario.actors where actor.kind == .system {
            owners[actor.id] = .system
        }
        let places = try Self.places(scenario: scenario, records: records)
        for (index, row) in scenario.tables.scopes.enumerated() {
            guard let facts = attribution.facts(startedAs: row.session), let session = facts.session else {
                throw .incompleteRecord
            }
            let actor = facts.actor
            let owner = try Self.owner(registryKey: facts.registryKey, sampleKey: row.sampleKey)
            var scope = row.preset.scope(
                id: ScopeID(rawValue: DemoIdentifier.uuid(.scope, index)),
                owner: owner,
                project: actor.project.map { _ in ProjectID(rawValue: DemoIdentifier.uuid(.project, index)) }
            )
            scope.onNew = row.onNew ?? scope.onNew
            for service in row.learned {
                guard let place = places[service] else { throw .incompleteRecord }
                do {
                    try scope.mayReach.append(place.entry())
                } catch {
                    throw .model(error)
                }
            }
            for service in row.earlier {
                guard let place = places[service] else { throw .incompleteRecord }
                earlier[owner, default: []].append(place)
            }
            rows.append(Row(actor: actor.id, session: session, scope: scope, usualUpload: row.usualUpload))
            owners[actor.id] = owner
        }
    }

    /// Where the day's connections find each sample service that is off this Mac and kept.
    private static func places(
        scenario: DemoScenario,
        records: [ConnectionActivity]
    ) throws(DemoPolicyRefusal) -> [SampleService: DemoPlace] {
        guard scenario.destinations.count == SampleDay.services.count else { throw .incompleteRecord }
        let services = Dictionary(
            zip(scenario.destinations.map(\.id), SampleDay.services),
            uniquingKeysWith: { first, _ in first }
        )
        var places: [SampleService: DemoPlace] = [:]
        for record in records {
            guard let destination = scenario.destination(of: record.id), let service = services[destination.id],
                  places[service] == nil
            else {
                continue
            }
            places[service] = DemoPlace(record)
        }
        return places
    }

    /// Whose a scope is: the agent by its registry key, or by the sample data's own where the registry has none.
    private static func owner(registryKey: String?, sampleKey: String?) throws(DemoPolicyRefusal) -> ActorRef {
        guard let key = registryKey ?? sampleKey else { throw .incompleteRecord }
        do {
            return try .agent(key: AgentKey(rawValue: key))
        } catch {
            throw .model(error)
        }
    }
}
