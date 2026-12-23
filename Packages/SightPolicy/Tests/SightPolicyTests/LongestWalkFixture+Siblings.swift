// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy

/// What makes the longest walk longer still, as the review of the evaluator found: a knowledge base and grants full of
/// names beside the flow's, so that each search compares long names that are nearly alike, and a grant for every
/// session around the flow, each of which ended last of as many sessions as are read.
extension LongestWalk {
    /// A name beside one of the flow's: the same but for the end of its first label, which is no name of the flow's.
    static func sibling(_ index: Int, of names: Names) -> String {
        let letters = Array("0123456789abcdefghijklmno")
        let name = names.given[index % names.given.count]
        let number = index / names.given.count
        let ending = [number / 625, number / 25, number].map { letters[$0 % letters.count] }
        return "\(name.prefix(13))\(String(ending))\(name.dropFirst(16))"
    }

    /// The knowledge base of `classes(_:)` with names beside the flow's, 32 to a service, up to its share of the
    /// table's strings but for what the services' own keys take.
    static func fullClasses(_ names: Names) throws -> DestinationClasses {
        let perString = DestinationLimits.poolBytesPerString
        let own = names.claimed.reduce(8000) { $0 + $1.utf8.count + perString }
        let count = (DestinationLimits.tablePoolBytes - own) / (sibling(0, of: names).utf8.count + perString)
        let listed = try names.claimed.enumerated().map { place, domain in
            try DestinationClassesTests.service("s\(place)", domains: [domain])
        }
        let beside = try stride(from: 0, to: count, by: 32).map { start in
            try DestinationClassesTests.service(
                "z\(start / 32)",
                domains: (start ..< min(start + 32, count)).map { sibling($0, of: names) }
            )
        }
        return try DestinationClasses(identity: TableFixture.identity, services: listed + beside)
    }

    /// As many live grants as a policy may have: one for each session around the flow, on the flow's own address, and
    /// the rest for the sessions' agents, on as many names beside the flow's as the policy's share of the strings
    /// holds with its entries.
    static func siblingGrants(_ around: Around, _ names: Names) throws -> [Grant] {
        let hosts = (0 ..< 1550).map { Fixture.domain(sibling(50000 + $0, of: names)) }
        let actors = try around.agents.map(ActorRef.agent(key:))
        let sessions = try around.roots.enumerated().map { place, root in
            try Grant.forSession(
                id: TableFixture.grantID(90000 + place),
                root: root,
                destination: .address(twoAddresses),
                issued: TableFixture.issued
            )
        }
        return sessions + (sessions.count ..< TableBudget.mostInPolicy(.grants)).map { place in
            grant(place, actors[place % actors.count], hosts[place % hosts.count])
        }
    }

    /// A moment when every session around the flow has ended, after as many others as are read with them, and as many
    /// grants wait as are read, on names that the program only claimed.
    static func moment(_ around: Around, _ names: Names) throws -> EvaluationMoment {
        let actors = try around.agents.map(ActorRef.agent(key:))
        let others = (0 ..< EvaluationMoment.endedSessionsRead - around.roots.count).map { place in
            TableFixture.root(pid: Int32(20000 + place), agent: around.agents[place % around.agents.count])
        }
        return EvaluationMoment(
            time: DecisionCase.now,
            waitingGrants: (0 ..< EvaluationMoment.waitingGrantsRead).map { place in
                grant(80000 + place, actors[place % actors.count], Fixture.domain(names.claimed[place]))
            },
            endedSessions: others + around.roots
        )
    }
}
