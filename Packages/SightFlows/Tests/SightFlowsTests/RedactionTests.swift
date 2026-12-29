// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
@testable import SightFlows
import SightNet
import Testing

/// Nothing prints observed text: a path, a name, a host or an address shows as a placeholder however it is printed.
@Suite("Redacted printing")
struct RedactionTests {
    static let marker = "Marker7f3a"
    static let path = ObservedString("/Applications/\(marker).app/Contents/MacOS/\(marker)")
    static let address = InternetAddress.ipv4(198, 51, 100, 77)

    /// Every way a value can be printed.
    static func printed(_ value: Any) -> [String] {
        var dumped = ""
        dump(value, to: &dumped)
        return [String(describing: value), String(reflecting: value), "\(value)", dumped]
    }

    /// Whether a printed form shows any of the observed text.
    static func shows(_ text: String) -> Bool {
        [marker, "198", "51", "100", "77", "example", "3325256781"].contains { text.contains($0) }
    }

    static let process = try! FlowProcess(
        key: Fixture.processKey,
        path: .known(path),
        name: .known(ObservedString(marker)),
        signing: .unknown(.notReported),
        parent: .unknown(.notReported),
        account: .known(.person)
    )

    static let actor = FlowActor(of: .program(path: path), sessionKind: nil)

    static func attribution() throws(FlowValueRefusal) -> FlowAttribution {
        try FlowAttribution(
            process: process,
            actor: actor,
            rootProgram: nil,
            strength: .observed,
            chainComplete: nil,
            rootRunning: nil,
            joinFlags: [],
            tool: .namedByProcess
        )
    }

    @Test func `every value that holds observed text prints as its placeholder`() throws {
        let (process, actor, attribution) = try (Self.process, Self.actor, Self.attribution())
        let host = ObservedHostName(name: ObservedString("\(Self.marker).example"), source: .flow)
        let facts = try Fixture.facts(remote: .known(Fixture.endpoint(Self.address, 443)), hostName: .known(host))
        let opening = try FlowOpening(
            run: FlowRunID(rawValue: 1),
            facts: facts,
            attribution: attribution,
            destination: facts.destination
        )
        let actorID = try ActorID(rawValue: #require(UUID(uuidString: "00000000-0000-4000-8000-00000000000C")))
        let record = try FlowRecord(
            revision: 1,
            run: FlowRunID(rawValue: 1),
            facts: facts,
            actorID: actorID,
            sessionID: nil,
            attribution: attribution,
            destination: facts.destination,
            firstContact: FlowFirstContact(forActor: .known(true), forMac: .known(true))
        )
        let batch = FlowBatch(changes: [.opened(opening), .updated(facts)])
        let name = try #require(actor.fallbackName)
        Self.expectPlaceholders([
            (ActorKey(of: .program(path: Self.path)), "<actor key>"),
            (actor, "<actor>"),
            (name, "<actor name>"),
            (DestinationKey.address(Self.address), "<destination key>"),
            (DestinationKey.thisMac(port: 8080), "<destination key>"),
            (facts, "<connection facts>"),
            (process, "<process>"),
            (process.program, "<program>"),
            (attribution, "<attribution>"),
            (opening, "<opening>"),
            (record, "<flow record>"),
            (FlowChange.updated(facts), "<flow change>"),
            (batch, "<flow batch>"),
        ])
    }

    @Test func `a session's project and host print as placeholders`() throws {
        let project = try FlowProject(id: nil, path: Self.path)
        let session = try Fixture.session(project: .known(project), hostName: .known(ObservedString(Self.marker)))
        let identifier = try #require(UUID(uuidString: "00000000-0000-4000-8000-00000000000C"))
        let record = try FlowSessionRecord(
            id: SessionID(rawValue: identifier),
            actorID: ActorID(rawValue: identifier),
            outerID: nil,
            session: session
        )
        let program = FlowRootProgram(session: Fixture.root, path: .known(Self.path), signing: .unknown(.notReported))
        Self.expectPlaceholders([
            (program, "<root program>"),
            (project, "<project>"),
            (session, "<session>"),
            (record, "<session record>"),
            (FlowBatch(sessions: [session]), "<flow batch>"),
        ])
    }

    static func expectPlaceholders(_ values: [(Any, String)]) {
        for (value, placeholder) in values {
            for form in printed(value) {
                #expect(!shows(form), "\(placeholder) printed observed text")
                #expect(form.contains(placeholder))
            }
            #expect(String(describing: value) == placeholder)
        }
    }

    @Test func `a fact prints whether it is known and its reason, never its value`() {
        let known = FlowFact<Endpoint>.known(Fixture.endpoint(Self.address, 443))
        for form in Self.printed(known) {
            #expect(!Self.shows(form))
        }
        #expect(String(describing: known) == "known(<value>)")
        #expect(String(describing: FlowFact<Endpoint>.unknown(.notKept)) == "unknown(notKept)")
        let host = FlowSessionFact<ObservedString>.known(ObservedString(Self.marker))
        for form in Self.printed(host) {
            #expect(!Self.shows(form))
        }
        #expect(String(describing: host) == "known(<value>)")
        #expect(String(describing: FlowSessionFact<ObservedString>.absent) == "absent")
        #expect(String(describing: FlowSessionFact<ObservedString>.unknown(.notKept)) == "unknown(notKept)")
    }
}
