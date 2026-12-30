// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
@testable import SightExplain
import SightNet
import SightPolicy
@testable import SightPresentation
@testable import SightUI
import Testing

/// Sight keeps no place of a session whose program is a browser, or one the person treats as one. The store clears them
/// by and by, and until then they can still be in what Glance reads: none of them may be drawn or spoken.
@Suite(.hangCeiling)
@MainActor
struct GlanceActorsBrowserTests {
    /// A place, and a mark in its words that nothing else of the day has.
    struct Place {
        let destination: Destination
        let mark: String
    }

    /// One of each kind that the day can have: a source that only looks has a name for none.
    static func places(isLooked: Bool) throws -> [Place] {
        let bare = [
            Place(destination: NetworkProgramsTests.address(77), mark: "203.0.113.77"),
            Place(destination: NetworkProgramsTests.port(61234), mark: "this mac"),
        ]
        guard !isLooked else { return bare }
        let host = try Destination.BoundName(
            host: #require(HostName(ObservedString("files.drop.example"))), source: .flow
        )
        let service = try Destination.Naming.service(
            ServiceKey("example-drop"), name: ServiceName(validated: ObservedString("Example Drop")), host: .known(host)
        )
        return bare + [
            Place(
                destination: Destination(naming: .host(host), claim: nil, category: nil, ownerKnown: false),
                mark: "files.drop.example"
            ),
            Place(
                destination: Destination(naming: service, claim: nil, category: nil, ownerKnown: false),
                mark: "example drop"
            ),
        ]
    }

    /// Claude Code's session of the sample day in acme-api with one connection alone, open now, to a place.
    static func reading(
        to destination: Destination, isLooked: Bool, isBrowser: Bool
    ) throws -> GivenDay {
        let day = try isLooked ? GlanceDay.looked() : GlanceDay.reading()
        let subject = try AgentsDay.session(named: "Claude Code", in: "acme-api").subject
        var kept: ConnectionActivity?
        let others = day.inputs.filter { input in
            guard case let .connection(record) = input, record.subject.session == subject.session else { return true }
            if record.end == nil {
                kept = record
            }
            return false
        }
        let connection = try #require(kept).going(to: destination)
        let session = try #require(subject.session)
        return day.with {
            $0.inputs = [.connection(connection)] + others
            $0.treatedAsBrowsers = isBrowser ? [session] : []
        }
    }

    /// All that Glance draws and speaks of a day with the session's row open, the row's line and its places.
    struct Words {
        let all: [String]
        let line: String?
        let places: GlancePlaces
    }

    static func words(_ reading: GivenDay) async throws -> Words {
        let closed = try await GlanceDay.list(GlanceDay.read(reading).actors)
        let row = try #require(closed.rows.first { AgentsDay.drawn($0.project) == "acme-api" })
        let read = await GlanceDay.read(reading, opening: row.id)
        let list = try GlanceDay.list(read.actors)
        let places = try #require(read.opened?.places)
        let status = GlanceStatus(
            read.header, connectivity: .connected, holds: nil, now: AgentsDay.now, context: ActivityDemoTests.context
        )
        var all = [status.sentence, status.detail, list.more, list.notice, list.online?.line, list.online?.more]
        for row in list.rows {
            all += [row.name, row.project, row.line, row.opens?.show, row.opens?.hide].map(AgentsDay.drawn)
            all += [GlanceSpoken.row(row).label, GlanceSpoken.help(row)]
            all += [true, false].map { isOpen in
                row.opens.map { GlanceSpoken.disclosure($0, isOpen: isOpen).label }
            }
        }
        for program in list.online?.programs ?? [] {
            all += [AgentsDay.drawn(program.name), program.detail, GlanceSpoken.program(program).label]
        }
        for place in places.rows {
            all += [place.title, place.detail].map(NetworkRowMappingTests.drawn)
            all += [place.received, place.sent, place.spokenAmounts, GlanceSpoken.place(place).label]
        }
        all += [places.more, places.period]
        return Words(all: all.compactMap(\.self), line: AgentsDay.drawn(row.line), places: places)
    }

    @Test(arguments: [false, true])
    func `no row, line, place or spoken sentence names a place of a browser's session`(isLooked: Bool) async throws {
        for place in try Self.places(isLooked: isLooked) {
            let kept = try await Self.words(Self.reading(to: place.destination, isLooked: isLooked, isBrowser: false))
            #expect(kept.all.contains { $0.lowercased().contains(place.mark) }, "\(place.mark) is there to be hidden")
            let hidden = try await Self.words(Self.reading(to: place.destination, isLooked: isLooked, isBrowser: true))
            #expect(!hidden.all.contains { $0.lowercased().contains(place.mark) }, "\(place.mark)")
            #expect(!hidden.all.contains { $0.lowercased().contains("drop") })
            // The row says that it is connected, and is the same whichever place it is.
            #expect(hidden.line == (isLooked ? "Connected to an address" : "Talking to an address"))
            // The open row says why, in the Agents list's words, and never that Sight couldn't.
            #expect(GlanceDay.titles(hidden.places) == ["Not kept"])
            #expect(hidden.places.rows.first?.detail?.spoken
                == "Sight treats Claude Code as a browser and doesn't keep what it's connected to.")
            #expect(hidden.places.more == nil && !hidden.all.contains { $0.contains("couldn't") })
        }
    }
}
