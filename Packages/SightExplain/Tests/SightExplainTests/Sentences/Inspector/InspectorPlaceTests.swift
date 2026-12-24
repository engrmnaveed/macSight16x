// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
@testable import SightExplain
import SightNet
import SightPolicy
import Testing

/// The facts of Where: a host only when its name is tied to the address, a hidden name said as hidden, and another
/// account's connection by its address alone.
struct InspectorPlaceTests {
    static func content(_ destination: Destination, remote: Observed<Endpoint>? = nil) throws -> InspectorContent {
        try Inspections.content(Inspections.connection(destination, remote: remote))
    }

    static let hiddenWhy = "Sight couldn't see which site this connection goes to. It can only show the address."

    // MARK: Names

    @Test func `an address with no name says that its name is hidden, and gives no source for one`() throws {
        let content = try Self.content(Places.address(.ipv4(203, 0, 113, 42)))
        #expect(try content.lines(.host) == ["Name hidden / \(Self.hiddenWhy)"])
        #expect(try content.field(.host).lines.map(\.isKnown) == [false])
        #expect(!content.fields.place.contains { $0.id == .nameFrom })
        #expect(try content.lines(.addressAndPort) == ["203.0.113.42:443"])
        #expect(try content.lines(.category) == ["Unrecognized"])
        #expect(content.path.host.title.text == "Name hidden")
        #expect(!content.path.host.isKnown)
    }

    @Test func `where names are not covered the host is not named yet, and its category not known`() throws {
        let content = try Self.content(Places.address(.ipv4(198, 51, 100, 10), .notCovered))
        #expect(try content.lines(.host) == [
            "Not named yet / Sight can't see lookups on this Mac, so it has no name for this address.",
        ])
        #expect(try content.lines(.category) == ["Not known"])
        #expect(try content.lines(.owner) == ["Not known"])
    }

    /// The lead's ruling Q11 on M2-13 and policy-engine §3.1: a program can claim any name, so a claim is never the
    /// host and never the path's name.
    @Test func `a name the program only claimed is a claim, never the host`() throws {
        let content = try Self.content(Places.address(.ipv4(203, 0, 113, 42), claim: "api.claimed.example"))
        #expect(try content.lines(.host) == [
            "Name hidden / Its first connection sent the name api.claimed.example, which Sight can't confirm.",
        ])
        #expect(content.path.host.title.text == "Name hidden")
        #expect(!content.fields.place.contains { $0.id == .nameFrom })
        #expect(try content.lines(.owner) == ["Not known"])
        let note = try #require(content.field(.host).lines.first?.note).reading(.styled)
        #expect(note.names.map(\.slot) == [.claim])
        #expect(try content.field(.host).lines.first?.text.reading().names.isEmpty == true)
    }

    /// A claim beside a name tied to the address, on a service or a host, is nowhere in the inspector.
    @Test func `a claim beside a bound name is not shown at all`() throws {
        let content = try Self.content(Places.host("files.drop.example", claim: "api.claimed.example"))
        #expect(try content.lines(.host) == ["files.drop.example"])
        #expect(!content.everything.contains("claimed"))
    }

    @Test func `a long host is cut at its head, never inside its registrable domain`() throws {
        let labels = String(repeating: "github.com.", count: 6)
        let content = try Self.content(Places.host(labels + "evil.example"))
        let host = try #require(content.lines(.host).first)
        #expect(host.hasPrefix("\u{2026}"))
        #expect(host.hasSuffix(".evil.example"))
    }

    // MARK: The service

    @Test func `a service shows its host, its owner from the knowledge base and its category`() throws {
        let owner = try ServiceOwner(validated: ObservedString("Example Owner"), of: ServiceKey("github"))
        let inspection = try Inspections.make(Inspections.connection(Destinations.github()), owner: owner)
        let content = try Inspections.content(inspection)
        #expect(try content.lines(.host) == ["api.github.com"])
        #expect(try content.lines(.nameFrom) == ["Connection"])
        #expect(try content.lines(.owner) == ["Example Owner"])
        #expect(try content.lines(.category) == ["Code hosting"])
    }

    @Test func `a service known by its address alone has a host that is not known`() throws {
        let destination = try Destination(
            naming: .service(
                ServiceKey("github"),
                name: ServiceName(validated: ObservedString("GitHub")),
                host: .unknown(.notReported)
            ),
            claim: nil,
            category: .codeHosting,
            ownerKnown: false
        )
        let content = try Self.content(destination)
        #expect(try content.lines(.host) == ["Not known"])
        #expect(!content.fields.place.contains { $0.id == .nameFrom })
    }

    /// The guide lists the categories in one line (§5), and every one a file can name has its word there.
    @Test func `every category reads as the copy guide names it`() throws {
        let line = try CopyGuide.line(startingWith: "**Destination categories**")
        for category in DestinationCategory.allCases {
            let word = try #require(CategoryWord(CategoryKey(category)))
            #expect(line.contains(word.text()), "\(word.text())")
        }
        #expect(line.contains(CategoryWord.unrecognized.text()))
        #expect(throws: Never.self) { try CopyGuide.line(startingWith: "**This Mac only**") }
        #expect(try CategoryWord(CategoryKey("file-drop")) == nil)
    }

    /// The mark beside the category is given with the content, so a view draws it without reading the word: it is there
    /// exactly where the category reads "Unrecognized".
    @Test func `the mark for an unrecognized destination is there exactly where the word is`() throws {
        let owner = try ServiceOwner(validated: ObservedString("Example Owner"), of: ServiceKey("github"))
        let service = try Inspections.make(Inspections.connection(Destinations.github()), owner: owner)
        let cases: [(content: InspectorContent, isUnrecognized: Bool)] = try [
            (Self.content(Places.host("files.drop.example")), true),
            (Self.content(Places.address(.ipv4(203, 0, 113, 42))), true),
            (Self.content(Places.address(.ipv4(198, 51, 100, 10), .notCovered)), false),
            (Inspections.content(service), false),
            (Self.content(Places.thisMac(5432)), false),
        ]
        for item in cases {
            let word = try item.content.lines(.category)
            #expect(item.content.isUnrecognized == item.isUnrecognized, "\(word)")
            #expect((word == ["Unrecognized"]) == item.isUnrecognized, "\(word)")
        }
        let another = try Inspections.content(Inspections.make(ConnectionInspectionTests.anotherAccounts()))
        #expect(!another.isUnrecognized && !another.fields.place.contains { $0.id == .category })
    }

    // MARK: This Mac

    @Test func `this Mac is named from the address alone, with its port and no owner`() throws {
        let service = Destination(
            naming: .thisMac(name: ServiceName(validated: ObservedString("Postgres")), port: .known(5432)),
            claim: nil, category: nil, ownerKnown: false
        )
        let content = try Self.content(service)
        #expect(try content.lines(.host) == ["This Mac / Postgres"])
        #expect(try content.lines(.addressAndPort) == ["127.0.0.1:5432"])
        #expect(try content.lines(.category) == ["This Mac only"])
        #expect(!content.fields.place.contains { $0.id == .owner || $0.id == .nameFrom })
        #expect(try Self.content(Places.thisMac(5432)).lines(.host) == ["This Mac"])
    }

    // MARK: The address

    @Test func `the address is written from its bytes, whole, with its port where that can be one`() throws {
        let six = try #require(InternetAddress(octets: [0x20, 0x01, 0x0D, 0xB8] + Array(repeating: 0xAB, count: 12)))
        let content = try Self.content(Places.address(six))
        #expect(try content.lines(.addressAndPort) == ["[2001:db8:abab:abab:abab:abab:abab:abab]:443"])
        let host = try Places.host("files.drop.example")
        let portless = Endpoint(address: .ipv4(203, 0, 113, 77), port: 0)
        #expect(try Self.content(host, remote: .known(portless)).lines(.addressAndPort) == ["203.0.113.77"])
    }

    @Test func `a far end that is not known is not known, but for the address a destination already names`() throws {
        let host = try Self.content(Places.host("files.drop.example"), remote: .unknown(.notReported))
        #expect(try host.lines(.addressAndPort) == ["Not known"])
        #expect(host.path.address.title.text == "Not known")
        #expect(!host.path.address.isKnown)
        let address = try Self.content(Places.address(.ipv4(203, 0, 113, 42)), remote: .unknown(.notReported))
        #expect(try address.lines(.addressAndPort) == ["203.0.113.42"])
        // A port with no address is not said alone.
        let port = try Self.content(Places.thisMac(5432), remote: .unknown(.notReported))
        #expect(try port.lines(.addressAndPort) == ["Not known"])
    }

    // MARK: First seen

    struct Sighting: Sendable, CustomTestStringConvertible {
        let actor: Observed<Bool>
        let mac: Observed<Bool>
        var actorDate: Date?
        var macDate: Date?
        var now = SampleTime.now
        let lines: [String]

        var testDescription: String {
            lines.joined(separator: "; ")
        }
    }

    /// The lead's ruling Q16 on M2-13: a date only where a source holds one.
    @Test(arguments: [
        Sighting(
            actor: .known(true), mac: .known(true),
            lines: ["New today, 09:40:07 / for this app and for this Mac"]
        ),
        Sighting(
            actor: .known(true), mac: .known(false),
            lines: ["New today, 09:40:07 / for this app", "Seen before / for this Mac"]
        ),
        Sighting(
            actor: .known(false), mac: .known(false),
            lines: ["Seen before / for this app and for this Mac"]
        ),
        Sighting(
            actor: .unknown(.notReported), mac: .unknown(.notReported),
            lines: ["Not known / for this app and for this Mac"]
        ),
        Sighting(
            actor: .unknown(.notReported), mac: .known(false),
            lines: ["Not known / for this app", "Seen before / for this Mac"]
        ),
        Sighting(
            actor: .known(false), mac: .known(false),
            actorDate: SampleTime.at(8, 5), macDate: SampleTime.at(-24, 0),
            lines: ["Today at 08:05:00 / for this app", "Yesterday at 00:00:00 / for this Mac"]
        ),
        Sighting(
            actor: .known(true), mac: .known(true), now: SampleTime.at(24 + 10, 0),
            lines: ["New yesterday, 09:40:07 / for this app and for this Mac"]
        ),
        Sighting(
            actor: .known(true), mac: .known(true), now: SampleTime.at(72, 0),
            lines: ["New on 9 Dec, 09:40:07 / for this app and for this Mac"]
        ),
    ])
    func `first seen says new, a date a source holds, seen before, or not known`(_ sighting: Sighting) throws {
        func observed(_ date: Date?) -> Observed<Date> {
            date.map { .known($0) } ?? .unknown(.notReported)
        }
        let connection = try ConnectionInspectionTests.contact(sighting.actor, sighting.mac)
        let inspection = try Inspections.make(connection, firstSightings: .init(
            forActor: observed(sighting.actorDate),
            forMac: observed(sighting.macDate)
        ))
        #expect(try Inspections.content(inspection, now: sighting.now).lines(.firstSeen) == sighting.lines)
    }

    // MARK: Another account

    /// `../decisions.md` #62 a: its address, whose it is, and how much, and nothing that names its program or the
    /// account, in either reading, anywhere in the inspector.
    @Test func `another account's connection shows its address and names nothing`() throws {
        let content = try Inspections.content(Inspections.make(ConnectionInspectionTests.anotherAccounts()))
        #expect(!content.everything.contains("private"))
        #expect(content.actorKind == nil)
        #expect(content.fields.who.map(\.id) == [.actor])
        #expect(try content.lines(.actor) == ["Another account on this Mac"])
        #expect(content.fields.place.map(\.id) == [.host, .addressAndPort, .firstSeen])
        #expect(try content.lines(.host) == [
            "Name not shown / Sight shows another account's connection by its address alone.",
        ])
        #expect(try content.lines(.addressAndPort) == ["192.0.2.17:443"])
        #expect(try content.lines(.firstSeen) == ["Not known"])
        #expect(content.path.nodes.map(\.title.text) == [
            "Another account on this Mac", "Name not shown", "192.0.2.17:443",
        ])
        #expect(content.path.process == nil)
        #expect(content.summary.text == "This connection belongs to another account on this Mac. "
            + "Sight shows only its address and how much it carried.")
        #expect(content.summary.reading().names.isEmpty)
    }
}
