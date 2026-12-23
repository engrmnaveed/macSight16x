// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightDemo
import SightNet
import SightPolicy
import Testing

/// The sample day's policy as the tests read it.
enum SampleDayPolicy {
    /// The policy, made of the activity given or of the one with the bundled suffix list and registry.
    static func make(_ activity: DemoActivity? = nil, scenario: DemoScenario = Day.scenario) throws -> DemoPolicy {
        try DemoPolicy(scenario: scenario, activity: activity ?? Activity.make(scenario: scenario))
    }

    /// A scope's plain entry for a place that a history holds.
    static func entry(for place: KnownDestination) throws -> ScopeEntry {
        switch place {
        case let .service(key): ScopeEntry(.service(key))
        case let .name(host): try ScopeEntry(.host(DomainName(host.untrusted)))
        case let .address(address): ScopeEntry(.address(address))
        }
    }

    /// The places off this Mac that an actor's connections of the day went to, whatever became of them, as a history
    /// would hold them: worked out here from the provider's records, a browser's included, and not from the
    /// timeline's.
    static func places(of name: String) throws -> Set<KnownDestination> {
        let knowledgeBase = try Activity.make().knowledgeBase
        let actor = try #require(Day.scenario.actors.first { $0.name.untrusted == name })
        var places: Set<KnownDestination> = []
        for connection in Day.scenario.connections
            where connection.process.knownValue.map(actor.processes.contains) == true
        {
            let remote = try #require(connection.remote.knownValue)
            guard let given = connection.hostName.knownValue else {
                #expect(remote.address == .ipv4(127, 0, 0, 1), "a place with no name is not this Mac")
                continue
            }
            let host = try #require(HostName(given.name))
            if case let .service(match) = knowledgeBase.lookUp(host) {
                try places.insert(.service(ServiceKey(match.service.key.rawValue)))
            } else {
                places.insert(.name(host))
            }
        }
        return places
    }
}
