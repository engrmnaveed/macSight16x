// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightDemo
import SightExplain
import SightNet
@testable import SightPresentation
import SightUI
import Testing

/// The sample day as Glance's tests read it, and the same day as a source that only looks at connections now and then
/// would give it: every far end an address with no name, and no connection with an amount (`ListedDay.isOfLooks`).
@MainActor
enum GlanceDay {
    /// The sample day at a moment.
    static func reading(at moment: Date = AgentsDay.now) throws -> GivenDay {
        try GivenDay.sample(at: moment)
    }

    /// The same day, only looked at.
    static func looked(at moment: Date = AgentsDay.now) throws -> GivenDay {
        try looked(reading(at: moment))
    }

    /// A day as if its connections had only been looked at. The places keep apart: each has an address of its own.
    /// One that did not end was there at the last look, whenever it last carried something.
    static func looked(_ day: GivenDay) throws -> GivenDay {
        var places: [Destination.Naming] = []
        var ended: Set<ConnectionID> = []
        var lastLook: Date?
        for input in day.inputs {
            if case let .connection(connection) = input, connection.end != nil {
                ended.insert(connection.id)
            } else if case let .watermark(mark) = input, case let .known(read) = mark.connections {
                lastLook = read
            }
        }
        let inputs = try day.inputs.map { input in
            guard case let .connection(connection) = input else { return input }
            let known = places.firstIndex(of: connection.destination.naming)
            if known == nil {
                places.append(connection.destination.naming)
            }
            return try .connection(connection.looked(
                at: UInt8(known ?? places.count - 1) + 1,
                until: ended.contains(connection.id) ? nil : lastLook
            ))
        }
        let looks = ProviderCapabilities.sampling
        return day.with {
            $0.inputs = inputs
            $0.countedSince = .unknown(.notCovered)
            $0.connections = .seen(looks.coverage, areDecided: looks.canEnforce)
        }
    }

    /// The day read as far as it is but for the connections, which were read through `connections`, and the processes
    /// where a test gives how far.
    static func reading(
        _ day: GivenDay,
        connectionsThrough connections: Observed<Date>,
        processesThrough processes: Observed<Date>? = nil,
        now: Date = AgentsDay.now
    ) -> GivenDay {
        day.read(through: Watermark(connections: connections, processes: processes ?? .known(now), now: now))
    }

    /// The words of a day under the strip and in the header, as one read makes them.
    static func read(
        _ day: GivenDay,
        at moment: Date = AgentsDay.now,
        isOffline: Bool = false,
        opening row: AgentRow.Identity? = nil
    ) async -> GlanceActorsWording.Read {
        await read(day.reading, at: moment, isOffline: isOffline, opening: row)
    }

    /// The same of a reading.
    static func read(
        _ reading: AgentsReading,
        at moment: Date = AgentsDay.now,
        isOffline: Bool = false,
        opening row: AgentRow.Identity? = nil
    ) async -> GlanceActorsWording.Read {
        let source = AgentsSource(browsers: .sampleDay) { _ in reading }
        return await GlanceActorsWording(source: source, context: ActivityDemoTests.context)
            .words(
                of: (reading, source.browsers.edition), at: moment, isOffline: isOffline, opening: row,
                identities: AgentsIdentities()
            )
    }

    /// The list of a read, or a failure where it gave something else.
    static func list(_ actors: GlanceActors) throws -> GlanceActorList {
        guard case let .listed(list) = actors else { throw AgentsFixtureFailure.otherPage }
        return list
    }

    /// The names of the places of an open row, as they are drawn.
    static func titles(_ places: GlancePlaces) -> [String] {
        places.rows.map { String($0.title.text.characters) }
    }

    /// The names of a list's rows, as they are drawn.
    static func names(_ list: GlanceActorList) -> [String?] {
        list.rows.map { AgentsDay.drawn($0.name) }
    }

    /// What a list's rows say under their names.
    static func lines(_ list: GlanceActorList) -> [String?] {
        list.rows.map { AgentsDay.drawn($0.line) }
    }
}

private extension ConnectionActivity {
    /// The same connection as a source that looks at intervals gives it: to an address, with no name, no amount, no
    /// verdict and no hold. `lastLook` is the look that saw it last, where that is later than its own last moment.
    func looked(at host: UInt8, until lastLook: Date?) throws -> ConnectionActivity {
        let address = InternetAddress.ipv4(198, 51, 100, host)
        return try ConnectionActivity(
            id: id,
            subject: subject,
            tool: tool,
            destination: Destination(
                naming: .address(address, nameUnknown: .notCovered), claim: nil, category: nil, ownerKnown: false
            ),
            remote: .known(Endpoint(address: address, port: 443)),
            direction: .unknown(.notReported),
            bytes: .unknown(.notCovered),
            firstSeen: firstSeen,
            firstSeenIsStart: false,
            lastSeen: max(lastSeen, lastLook ?? lastSeen),
            end: end,
            firstContact: firstContact,
            verdict: nil,
            reason: nil,
            hold: nil,
            coverage: ProviderCapabilities.sampling.coverage,
            interval: ProviderCapabilities.sampling.interval
        )
    }
}
