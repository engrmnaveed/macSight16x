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

    @Test func `a browser's own connection given with where it went is refused`() throws {
        let connection = try Inspections.connection(Places.host("news.example"))
        #expect(throws: InspectionRefusal.browsersConnection) {
            try Inspections.make(connection, isBrowsers: .known(true))
        }
        #expect(throws: Never.self) { try Inspections.make(connection) }
    }

    @Test(arguments: [UnknownReason.notCovered, .notReported])
    func `a connection that may be a browser's own is refused`(_ reason: UnknownReason) throws {
        let connection = try Inspections.connection(Places.host("news.example"))
        #expect(throws: InspectionRefusal.browserNotKnown) {
            try Inspections.make(connection, isBrowsers: .unknown(reason))
        }
    }

    /// `../decisions.md` #98, point 1: a browser inside an agent's or a bot's session is that agent's activity.
    @Test(arguments: [Observed<Bool>.known(true), .known(false), .unknown(.notReported)])
    func `a browser inside an agent's session is that agent's, and is inspected`(_ isBrowsers: Observed<Bool>) throws {
        let connection = try Inspections.connection(
            Places.host("news.example"),
            subject: Subjects.registered("Claude Code")
        )
        #expect(throws: Never.self) { try Inspections.make(connection, isBrowsers: isBrowsers) }
    }

    /// A browser's own as the store gives it holds nothing of where it went, so it may be shown, and nothing can be
    /// added to it.
    @Test(arguments: [Observed<Bool>.known(true), .known(false), .unknown(.notReported)])
    func `a connection whose destination is not kept is inspected, with nothing of where it went`(
        _ isBrowsers: Observed<Bool>
    ) throws {
        let connection = try Inspections.notKept()
        #expect(throws: Never.self) { try Inspections.make(connection, isBrowsers: isBrowsers) }
        #expect(throws: InspectionRefusal.detailOfDestinationNotKept) {
            let local = Endpoint(address: .ipv4(192, 0, 2, 10), port: 50123)
            return try Inspections.make(connection, isBrowsers: isBrowsers, local: .known(local))
        }
        for sightings in [
            Sightings(forActor: .known(SampleTime.at(8, 0)), forMac: Self.notKnown),
            Sightings(forActor: Self.notKnown, forMac: .known(SampleTime.at(8, 0))),
        ] {
            #expect(throws: InspectionRefusal.detailOfDestinationNotKept) {
                try Inspections.make(connection, isBrowsers: isBrowsers, firstSightings: sightings)
            }
        }
        let owner = try ServiceOwner(validated: ObservedString("Example Owner"), of: ServiceKey("github"))
        #expect(throws: InspectionRefusal.ownerDisagrees) {
            try Inspections.make(connection, isBrowsers: isBrowsers, owner: owner)
        }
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
                connection: connection, isBrowsers: .known(false), local: .unknown(.notReported),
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

    /// A hold's times are this connection's own part in it, so none falls outside the time it was open.
    @Test func `a hold outside its connection's own life is refused`() throws {
        let stopped = try Inspections.keptStopped()
        let (from, until) = (Inspections.heldFrom, Inspections.heldUntil)
        let nan = Observed.known(Date(timeIntervalSinceReferenceDate: .nan))
        let good = try [
            Self.span(),
            Span(start: .known(from.addingTimeInterval(1)), end: .known(until.addingTimeInterval(-1))),
            Span(start: .known(until), end: .known(until)),
            Span(start: Self.notKnown, end: .known(until)),
            Span(start: Self.notKnown, end: Self.notKnown),
        ]
        for span in good {
            #expect(throws: Never.self) { try Inspections.make(stopped, hold: span) }
        }
        let bad = try [
            // Hours before the connection, and hours after: the review's own case.
            Span(start: .known(SampleTime.at(3, 0)), end: .known(SampleTime.at(11, 0))),
            Span(start: .known(from.addingTimeInterval(-0.001)), end: .known(until)),
            Span(start: .known(from), end: .known(until.addingTimeInterval(0.001))),
            Span(start: .known(until.addingTimeInterval(1)), end: Self.notKnown),
            Span(start: Self.notKnown, end: .known(from.addingTimeInterval(-1))),
            Span(start: nan, end: Self.notKnown),
            Span(start: Self.notKnown, end: nan),
        ]
        for span in bad {
            #expect(throws: InspectionRefusal.holdOutsideConnection) { try Inspections.make(stopped, hold: span) }
        }
    }

    /// A connection still open has no last moment yet: its last sighting can be older than its hold.
    @Test func `an open connection's hold may be later than its last sighting, never earlier than its first`() throws {
        let host = try Places.host("files.drop.example")
        let answered = HoldFacts(id: HoldID(), attempted: .known(1_200_000), outcome: .allowedOnce)
        let open = try Inspections.connection(host, hold: answered, ended: false)
        #expect(open.lastSeen == Inspections.heldFrom)
        #expect(throws: Never.self) { try Inspections.make(open, hold: Self.span()) }
        let before = Observed.known(Inspections.heldFrom.addingTimeInterval(-1))
        #expect(throws: InspectionRefusal.holdOutsideConnection) {
            try Inspections.make(open, hold: Span(start: before, end: .known(Inspections.heldUntil)))
        }
    }

    @Test func `an inspection prints as a placeholder and is not coded`() throws {
        let inspection = try Inspections.make(Inspections.keptStopped(), hold: Self.span())
        #expect("\(inspection)" == "<connection inspection>")
        #expect(Mirror(reflecting: inspection).children.isEmpty)
        #expect(!(ConnectionInspection.self is any Encodable.Type))
    }
}

// MARK: - The process

extension ConnectionInspectionTests {
    struct Pair: Sendable, CustomTestStringConvertible {
        let tool: ConnectionActivity.Tool
        let process: String?
        var isRefused = false
        let testDescription: String
    }

    /// The path would name one program and the summary another. A short name is what the system keeps of a program's
    /// name, 15 bytes at most and up to 3 fewer where that would split a character.
    @Test(arguments: [
        Pair(tool: .named(ObservedString("curl")), process: "curl", testDescription: "the same"),
        Pair(tool: .named(ObservedString("curl")), process: "wget", isRefused: true, testDescription: "another"),
        Pair(tool: .named(ObservedString("curl")), process: "curlie", isRefused: true, testDescription: "longer"),
        Pair(tool: .named(ObservedString("curlie")), process: "curl", isRefused: true, testDescription: "shorter"),
        Pair(tool: .named(ObservedString("curl")), process: "", isRefused: true, testDescription: "empty"),
        Pair(tool: .named(ObservedString("curl")), process: nil, testDescription: "a process with no name"),
        Pair(tool: .subjectItself, process: "wget", testDescription: "the subject's own program"),
        Pair(tool: .notKnown(.notReported), process: "wget", testDescription: "a tool not known"),
        Pair(
            tool: .named(ObservedString("example-long-tool-name")), process: "example-long-to",
            testDescription: "cut to 15 bytes"
        ),
        Pair(
            tool: .named(ObservedString("example-long-to")), process: "example-long-tool-name",
            testDescription: "the tool cut to 15 bytes"
        ),
        Pair(
            tool: .named(ObservedString("example-long\u{1F527}tool")), process: "example-long",
            testDescription: "cut to 12, before a character of 4 bytes"
        ),
        Pair(
            tool: .named(ObservedString("example-long-tool-name")), process: "example-lon", isRefused: true,
            testDescription: "cut to 11, which no cut leaves"
        ),
        Pair(
            tool: .named(ObservedString("example-long-tool-name")), process: "example-long-too", isRefused: true,
            testDescription: "cut to 16, which no cut leaves"
        ),
        Pair(
            tool: .named(ObservedString("example-long-tool-name")), process: "example-long-xx", isRefused: true,
            testDescription: "as long as a cut, and another"
        ),
        // Two ways to write one letter, which Swift's own comparison takes for the same text.
        Pair(
            tool: .named(ObservedString("caf\u{E9}")), process: "cafe\u{301}", isRefused: true,
            testDescription: "other bytes that read the same"
        ),
    ])
    func `a process that is not the program the connection names is refused`(_ pair: Pair) throws {
        let connection = try ConnectionActivityTests.activity(
            subject: Subjects.registered("Claude Code"),
            tool: pair.tool,
            destination: Places.host("api.code.example")
        )
        let chain = try Processes.alone(name: pair.process)
        if pair.isRefused {
            #expect(throws: InspectionRefusal.processDisagrees) {
                try Inspections.make(connection, processes: .known(chain))
            }
        } else {
            #expect(throws: Never.self) { try Inspections.make(connection, processes: .known(chain)) }
        }
    }
}
