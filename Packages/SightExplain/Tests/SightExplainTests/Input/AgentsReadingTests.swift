// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// What the Agents list reads of the day, which Glance's open rows are made from too.
struct AgentsReadingTests {
    static func reading(connections: AgentSessionReading.Connections) -> AgentsReading {
        AgentsReading(
            inputs: [], dayStart: Clock.at(0), connectionsCountedSince: .known(Clock.at(0)), connections: connections,
            sessions: [], recognizesBots: true
        )
    }

    /// The places of a session's open row in Glance go by this and its page by its own reading, so one day must have
    /// one answer: whatever the sources are, with a connection that shows more than they say, and with none at all.
    @Test func `what a session's day can know is what its page has it as, by the sources and not by its rows`() throws {
        let sampling = ProviderCapabilities.sampling
        let sources: [AgentSessionReading.Connections] = [
            .seen(sampling.coverage, areDecided: sampling.canEnforce), .seen(Record.coverage(), areDecided: true),
            .seen(Record.coverage(), areDecided: false), .notWatched,
        ]
        let looked = try Sessions.sampled(LedgerWords.address(9, .notCovered), from: 100)
        for connections in sources {
            for records in try [[], [looked], [looked, Sessions.service("GitHub")]] {
                let page = try AgentSessionReadingTests.reading(records, connections: connections)
                let day = page.day(at: Clock.at(3000))
                #expect(Self.reading(connections: connections).knowledge(of: day) == page.knowledge(of: day))
            }
        }
        let looks = try Sessions.day([looked])
        #expect(Self.reading(connections: sources[0]).knowledge(of: looks) == .looks)
        // The rows of this day show no name, and its source can have one.
        #expect(Self.reading(connections: sources[1]).knowledge(of: looks) == .everything)
        #expect(try Self.reading(connections: sources[0]).knowledge(of: Sessions.day([Sessions.service("GitHub")]))
            == .everything)
    }
}
