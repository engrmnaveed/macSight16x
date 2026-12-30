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

    /// The session of a sample actor, as the day's activity has it, or `nil` for an app, macOS and the possible agent.
    static func session(of actor: DemoActor, in activity: DemoActivity) throws -> SessionID? {
        try #require(activity.attribution.actors.first { $0.actor == actor }, "no such actor in the day").session
    }

    /// The scope of a sample actor in its session, or `nil` for one that has none.
    static func scope(of actor: DemoActor, in demo: DemoPolicy) throws -> Scope? {
        try session(of: actor, in: Activity.make()).flatMap { demo.scope(of: $0) }
    }

    /// The places off this Mac that an actor's connections of the day went to in all its sessions, whatever became of
    /// them, as a history would hold them: worked out here from the provider's records, a browser's included, and not
    /// from the timeline's.
    static func places(of name: String) throws -> Set<KnownDestination> {
        let knowledgeBase = try Activity.make().knowledgeBase
        let processes = Set(Day.scenario.actors.filter { $0.name.untrusted == name }.flatMap(\.processes))
        try #require(!processes.isEmpty)
        var places: Set<KnownDestination> = []
        for connection in Day.scenario.connections
            where connection.process.knownValue.map(processes.contains) == true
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
