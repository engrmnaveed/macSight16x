// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightExplain
import SightPolicy

/// The sample scopes (`SampleDay.scopeRows`) as a policy holds them, with what their rows say of their agents beside.
struct DemoScopes {
    /// Each scope and the sample actor it belongs to, in the tables' order.
    private(set) var scopes: [(actor: ActorID, scope: Scope)] = []

    /// The actors a policy can name: each scope's owner, and macOS. An app is named by its signature, and the sample
    /// apps have none.
    private(set) var owners: [ActorID: ActorRef] = [:]

    /// The places each owner had reached before the sample day and not on it.
    private(set) var earlier: [ActorRef: [DemoPlace]] = [:]

    /// How many bytes an owner usually uploads to a new service, where that is known.
    private(set) var usualUpload: [ActorRef: UInt64] = [:]

    /// Makes the scopes of the scenario's actors. `records` are the day's, which say where each sample service is.
    init(scenario: DemoScenario, records: [ConnectionActivity]) throws(DemoPolicyRefusal) {
        for actor in scenario.actors where actor.kind == .system {
            owners[actor.id] = .system
        }
        let places = try Self.places(scenario: scenario, records: records)
        for (index, row) in SampleDay.scopeRows.enumerated() {
            guard let actor = scenario.actors.first(where: { $0.name.untrusted == row.actor }) else {
                throw .incompleteRecord
            }
            let owner = try Self.owner(of: row)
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
            scopes.append((actor.id, scope))
            owners[actor.id] = owner
            usualUpload[owner] = row.usualUpload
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

    /// Whose scope a row is: the agent by its registry key, or by the sample data's own where the registry has none.
    private static func owner(of row: ScopeRow) throws(DemoPolicyRefusal) -> ActorRef {
        let registryKey = SampleDay.actorRows.first { $0.name == row.actor }?.registryKey
        guard let key = registryKey ?? row.sampleKey else { throw .incompleteRecord }
        do {
            return try .agent(key: AgentKey(rawValue: key))
        } catch {
            throw .model(error)
        }
    }
}
