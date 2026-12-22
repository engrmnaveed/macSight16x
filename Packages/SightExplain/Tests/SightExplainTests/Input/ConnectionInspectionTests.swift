// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
@testable import SightExplain
import SightNet
import SightPolicy
import Testing

/// What an inspection takes and refuses: whose connection it is, and parts that contradict each other.
struct ConnectionInspectionTests {
    typealias Sightings = ConnectionInspection.FirstSightings
    typealias Span = ConnectionInspection.HoldSpan

    static let notKnown = Observed<Date>.unknown(.notReported)

    static func span() throws -> Span {
        try Span(start: .known(Inspections.heldFrom), end: .known(Inspections.heldUntil))
    }

    static func anotherAccounts() throws -> ConnectionActivity {
        try Inspections.connection(
            Places.address(.ipv4(192, 0, 2, 17)),
            subject: Subject(
                id: ActorID(),
                session: nil,
                kind: .program,
                name: .observed(ObservedString("private-program")),
                basis: Subject.Basis(strength: .observed, rule: nil, sessionRootRunning: nil),
                account: .another
            )
        )
    }

    // MARK: Whose it is

    @Test func `a browser's own connection is refused`() throws {
        let connection = try Inspections.connection(Places.host("news.example"))
        #expect(throws: InspectionRefusal.browsersConnection) {
            try Inspections.make(connection, isBrowsers: true)
        }
        #expect(throws: Never.self) { try Inspections.make(connection) }
    }

    /// `../decisions.md` #98, point 1: a browser inside an agent's or a bot's session is that agent's activity.
    @Test func `a browser inside an agent's session is that agent's, and is inspected`() throws {
        let connection = try Inspections.connection(
            Places.host("news.example"),
            subject: Subjects.registered("Claude Code")
        )
        #expect(throws: Never.self) { try Inspections.make(connection, isBrowsers: true) }
    }

    @Test func `another account's connection is refused with its program, its actor's process or a session`() throws {
        let connection = try Self.anotherAccounts()
        #expect(throws: Never.self) { try Inspections.make(connection) }
        #expect(throws: InspectionRefusal.detailOfAnotherAccount) {
            try Inspections.make(connection, processes: .known(Processes.chain()))
        }
        #expect(throws: InspectionRefusal.detailOfAnotherAccount) {
            try Inspections.make(connection, actorProcess: Processes.curl)
        }
        let person = try Subjects.registered("Claude Code")
        let start = try SessionStart(subject: person, project: .unknown(.notReported), start: SampleTime.at(9, 12))
        #expect(throws: InspectionRefusal.detailOfAnotherAccount) {
            try Inspections.make(connection, session: .known(start))
        }
    }

    // MARK: The session

    @Test func `a session start must be the subject's own`() throws {
        let subject = try Subjects.registered("Claude Code")
        let connection = try Inspections.connection(Places.host("api.code.example"), subject: subject)
        func start(_ subject: Subject) throws -> Observed<SessionStart>? {
            try .known(SessionStart(subject: subject, project: .unknown(.notReported), start: SampleTime.at(9, 12)))
        }
        #expect(throws: Never.self) { try Inspections.make(connection, session: start(subject)) }
        #expect(throws: InspectionRefusal.sessionDisagrees) {
            try Inspections.make(connection, session: start(Subjects.registered("Claude Code")))
        }
        let app = try Inspections.connection(Places.host("api.code.example"))
        #expect(throws: InspectionRefusal.sessionDisagrees) {
            try Inspections.make(app, session: .unknown(.notReported))
        }
    }

    /// The helper above fills in a session that is not known, so the bare initializer is asked here.
    @Test func `a subject with a session needs its start, known or not`() throws {
        let subject = try Subjects.registered("Claude Code")
        let connection = try Inspections.connection(Places.host("api.code.example"), subject: subject)
        #expect(throws: InspectionRefusal.sessionDisagrees) {
            try ConnectionInspection(
                connection: connection, isBrowsers: false, local: .unknown(.notReported),
                transport: .unknown(.notReported), processes: .unknown(.notReported), actorProcess: nil,
                session: nil, owner: nil, firstSightings: Sightings(forActor: Self.notKnown, forMac: Self.notKnown),
                hold: nil
            )
        }
    }

    // MARK: The owner

    @Test func `an owner is the owner of the service the connection went to, and is there when it has one`() throws {
        let github = try Inspections.connection(Destinations.github())
        let owner = try ServiceOwner(validated: ObservedString("Example Owner"), of: ServiceKey("github"))
        let another = try ServiceOwner(validated: ObservedString("Example Owner"), of: ServiceKey("npm"))
        #expect(throws: Never.self) { try Inspections.make(github, owner: owner) }
        #expect(throws: InspectionRefusal.ownerDisagrees) { try Inspections.make(github, owner: another) }
        #expect(throws: InspectionRefusal.ownerDisagrees) { try Inspections.make(github) }
        let host = try Inspections.connection(Places.host("files.drop.example"))
        #expect(throws: InspectionRefusal.ownerDisagrees) { try Inspections.make(host, owner: owner) }
    }

    /// As a service's name (`ServiceNameTests`): no public way to make an owner but from the reader's entry.
    @Test func `an owner is made only from an entry of the knowledge base`() throws {
        let service = try #require(KnowledgeFixture.read().services.first)
        #expect(ServiceOwner(service: service).text.untrusted == "Example Owner")
        #expect(!(ServiceOwner.self is any Decodable.Type))
        let sources = Repository.root.appending(path: "Packages/SightExplain/Sources/SightExplain")
        let declaring = try SourceScan.files(in: sources).filter { file in
            let text = try SourceScan.code(of: file)
            return text.contains("struct ServiceOwner") || text.contains("extension ServiceOwner")
        }
        #expect(declaring.map(\.lastPathComponent) == ["ServiceOwner.swift"])
        let members = try SourceScan.code(of: #require(declaring.first))
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.hasPrefix("public init") || $0.hasPrefix("public static") || $0.hasPrefix("public func") }
        #expect(members == [
            "public init(service: DestinationService) {",
            "public static let placeholder = \"<service owner>\"",
        ])
    }

    // MARK: The first sightings

    static func contact(_ actor: Observed<Bool>, _ mac: Observed<Bool>) throws -> ConnectionActivity {
        try Inspections.connection(
            Places.host("files.drop.example"),
            firstContact: ConnectionActivity.FirstContact(forActor: actor, forMac: mac)
        )
    }

    @Test func `a first sighting that cannot be right beside the connection is refused`() throws {
        let seen = Inspections.heldFrom
        let (before, after) = (seen.addingTimeInterval(-60), seen.addingTimeInterval(1))
        let first = try Self.contact(.known(true), .known(false))
        let again = try Self.contact(.known(false), .known(false))
        let unsure = try Self.contact(.unknown(.notReported), .unknown(.notReported))
        let good: [(ConnectionActivity, Sightings)] = [
            (first, Sightings(forActor: .known(seen), forMac: .known(before))),
            (again, Sightings(forActor: .known(before), forMac: .known(before))),
            (again, Sightings(forActor: Self.notKnown, forMac: .known(before))),
            (unsure, Sightings(forActor: .known(seen), forMac: .known(before))),
        ]
        for (connection, sightings) in good {
            #expect(throws: Never.self) { try Inspections.make(connection, firstSightings: sightings) }
        }
        let bad: [(ConnectionActivity, Sightings)] = [
            // The first contact, seen at another time than the connection.
            (first, Sightings(forActor: .known(before), forMac: Self.notKnown)),
            // Not the first contact, and no earlier.
            (again, Sightings(forActor: .known(seen), forMac: Self.notKnown)),
            (unsure, Sightings(forActor: .known(after), forMac: Self.notKnown)),
            // The Mac's later than the actor's.
            (again, Sightings(forActor: .known(before.addingTimeInterval(-60)), forMac: .known(before))),
            (unsure, Sightings(forActor: .known(Date(timeIntervalSinceReferenceDate: .nan)), forMac: Self.notKnown)),
        ]
        for (connection, sightings) in bad {
            #expect(throws: InspectionRefusal.firstSightingDisagrees) {
                try Inspections.make(connection, firstSightings: sightings)
            }
        }
    }

    // MARK: The hold

    @Test func `a hold's times and the hold go together`() throws {
        let stopped = try Inspections.keptStopped()
        let waiting = try #require(ConnectionActivityTests.samples[2].build().first)
        let started = Observed.known(Inspections.heldFrom)
        #expect(throws: Never.self) { try Inspections.make(stopped, hold: Self.span()) }
        #expect(throws: Never.self) { try Inspections.make(stopped, hold: Span(start: started, end: Self.notKnown)) }
        #expect(throws: Never.self) { try Inspections.make(waiting, hold: Span(start: started, end: nil)) }
        #expect(throws: InspectionRefusal.holdDisagrees) { try Inspections.make(stopped) }
        #expect(throws: InspectionRefusal.holdDisagrees) {
            try Inspections.make(stopped, hold: Span(start: started, end: nil))
        }
        #expect(throws: InspectionRefusal.holdDisagrees) { try Inspections.make(waiting, hold: Self.span()) }
        let calm = try Inspections.connection(Places.host("files.drop.example"))
        #expect(throws: InspectionRefusal.holdDisagrees) { try Inspections.make(calm, hold: Self.span()) }
        #expect(throws: InspectionRefusal.holdEndsBeforeItStarts) {
            try Span(start: .known(Inspections.heldUntil), end: started)
        }
        #expect(throws: InspectionRefusal.holdEndsBeforeItStarts) {
            try Span(start: .known(Date(timeIntervalSinceReferenceDate: .nan)), end: started)
        }
    }

    @Test func `an inspection prints as a placeholder and is not coded`() throws {
        let inspection = try Inspections.make(Inspections.keptStopped(), hold: Self.span())
        #expect("\(inspection)" == "<connection inspection>")
        #expect(Mirror(reflecting: inspection).children.isEmpty)
        #expect(!(ConnectionInspection.self is any Encodable.Type))
    }
}
