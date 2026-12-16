// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import SightPolicy
import Testing

/// The Destination cell and the detail strip's fields.
extension ConnectionRowTests {
    // MARK: The destination

    @Test func `a service reads over its first host and how many others, and a host or address as not recognized`(
    ) throws {
        let agent = try Subjects.registered("Claude Code")
        let github = try Destinations.github()
        let hosts = try ["api.github.com", "github.com", "objects.githubusercontent.com"].map(DestinationTests.host)
        func cell(_ burst: Burst) -> String {
            let cell = DestinationCell(burst, context: Words.context)
            return cell.title.reading(.styled).text + " / " + (cell.detail?.reading(.styled).text ?? "-")
        }
        #expect(cell(Bursts.make(subject: agent, destination: github, connections: 3, hosts: hosts))
            == "GitHub / api.github.com and 2 more")
        #expect(cell(Bursts.make(subject: agent, destination: github, connections: 5, hosts: hosts, hostsLeftOut: 2))
            == "GitHub / api.github.com and at least 3 more")
        #expect(cell(Bursts.make(subject: agent, destination: github, hosts: Array(hosts.prefix(1))))
            == "GitHub / api.github.com")
        #expect(cell(Bursts.make(subject: agent, destination: github)) == "GitHub / -")
        #expect(try cell(Bursts.make(subject: agent, destination: Destinations.drop()))
            == "Not recognized / files.drop.example")
        let long = "a" + String(repeating: "b", count: 50) + ".files.drop.example"
        #expect(try cell(Bursts.make(subject: agent, destination: Places.host(long)))
            == "Not recognized / \u{2026}files.drop.example")
        #expect(try cell(Bursts.make(subject: agent, destination: Places.address(Destinations.codexAddress)))
            == "Not recognized / 203.0.113.42")
        #expect(try cell(Bursts.make(subject: agent, destination: Places.address(.ipv4(198, 51, 100, 10), .notCovered)))
            == "Not named yet / 198.51.100.10")
        // A name the program supplied is never where the connection went.
        let claimed = try Places.address(Destinations.codexAddress, claim: "api.github.com")
        #expect(cell(Bursts.make(subject: agent, destination: claimed)) == "Not recognized / 203.0.113.42")
        #expect(try cell(Bursts.make(
            subject: agent,
            destination: Places.host("files.drop.example", claim: "x.example")
        ))
            == "Not recognized / files.drop.example")
    }

    @Test func `this Mac reads as this Mac, over the service the knowledge base names there`() throws {
        let agent = try Subjects.registered("Claude Code")
        func cell(_ name: ServiceName?) -> String {
            let destination = Destination(
                naming: .thisMac(name: name, port: .known(5432)),
                claim: nil,
                category: nil,
                ownerKnown: false
            )
            let cell = DestinationCell(Bursts.make(subject: agent, destination: destination), context: Words.context)
            return cell.title.reading(.styled).text + " / " + (cell.detail?.reading(.styled).text ?? "-")
        }
        #expect(cell(ServiceName(validated: ObservedString("Postgres"))) == "This Mac / Postgres")
        #expect(cell(nil) == "This Mac / -")
        #expect(cell(ServiceName(validated: ObservedString("\u{200B}"))) == "This Mac / -")
    }

    @Test func `another account's connection reads as that account's, over its address alone`() throws {
        let other = try Subject(
            id: ActorID(),
            session: nil,
            kind: .program,
            name: .observed(ObservedString("GitHub")),
            basis: Subject.Basis(strength: .observed, rule: nil, sessionRootRunning: nil),
            account: .another
        )
        let address = try Places.address(Destinations.codexAddress)
        let row = try Self.row(Bursts.make(subject: other, destination: address))
        #expect(row.destination.title.reading(.styled).text == "Another account on this Mac")
        #expect(row.destination.detail?.reading(.styled).text == "203.0.113.42")
        #expect(row.destination.title.reading(.styled).names.isEmpty)
        #expect(row.detail.host?.reading(.styled).text == "203.0.113.42")
        // Even a destination with a site, which the input refuses, shows no site in the cell.
        let named = try Self.row(Bursts.make(subject: other, destination: Destinations.github()))
        #expect(named.destination.title.reading(.styled).text == "Another account on this Mac")
        #expect(named.destination.detail == nil)
        // The input records another account's connection with its address and no site name (decision 62 a).
        for destination in try [
            Destinations.github(),
            Destinations.drop(),
            Places.address(Destinations.codexAddress, claim: "api.github.com"),
        ] {
            #expect(throws: InputRefusal.siteNamedForAnotherAccount) {
                try SampleDay.record(other, destination, from: Clock.at(0))
            }
        }
        _ = try SampleDay.record(other, address, from: Clock.at(0))
        _ = try SampleDay.record(other, Places.thisMac(5432), from: Clock.at(0))
        // An address whose name is not covered still shows, as another account's (M20).
        let uncovered = try Places.address(.ipv4(198, 51, 100, 10), .notCovered)
        let quiet = try Self.row(Bursts.make(subject: other, destination: uncovered))
        #expect(quiet.destination.title.reading(.styled).text == "Another account on this Mac")
        #expect(quiet.destination.detail?.reading(.styled).text == "198.51.100.10")
        #expect(quiet.detail.host?.reading(.styled).text == "198.51.100.10")
    }

    @Test func `another account's connection keeps its account through the grouper and in its subject`() throws {
        let other = try Subject(
            id: ActorID(),
            session: nil,
            kind: .program,
            name: .observed(ObservedString("helperd")),
            basis: Subject.Basis(strength: .remembered, rule: nil, sessionRootRunning: nil),
            account: .another
        )
        // The burst's subject is made again with its weakest basis; the account is not part of the basis (M18).
        #expect(other.with(strength: .observed, sessionRootRunning: nil).account == .another)
        let address = try Places.address(Destinations.codexAddress)
        var grouper = BurstGrouper()
        _ = try grouper.apply([
            SampleDay.record(other, address, from: Clock.at(0), end: Clock.at(1)),
            Marks.watermark(2),
        ])
        let burst = try #require(grouper.bursts.first)
        #expect(burst.subject.account == .another)
        #expect(try Self.row(burst).destination.title.reading(.styled).text == "Another account on this Mac")
    }

    // MARK: The detail strip

    @Test func `who names the project only from the burst's own session and its own actor`() throws {
        let day = try SampleDay()
        let burst = try day.burst("09:26")
        let own = try #require(day.starts.first { $0.subject.session == burst.subject.session })
        let other = try #require(day.starts.first { $0.subject.session != burst.subject.session })
        #expect(DetailFields(burst, session: own, context: Words.context).who.reading(.styled).text
            == "Claude Code · acme-api")
        #expect(DetailFields(burst, session: other, context: Words.context).who.reading(.styled).text == "Claude Code")
        #expect(DetailFields(burst, session: nil, context: Words.context).who.reading(.styled).text == "Claude Code")
        // The same actor in another session: that session's project is not this line's.
        let again = try Subject(
            id: burst.subject.id,
            session: SessionID(),
            kind: burst.subject.kind,
            name: burst.subject.name,
            basis: burst.subject.basis
        )
        let later = try SessionStart(subject: again, project: .known(ObservedString("infra-scripts")), start: own.start)
        #expect(DetailFields(burst, session: later, context: Words.context).who.reading(.styled).text == "Claude Code")
        // Another actor with the same session identifier: its project is not this line's either (M13).
        let stranger = try Subject(
            id: ActorID(),
            session: burst.subject.session,
            kind: burst.subject.kind,
            name: burst.subject.name,
            basis: burst.subject.basis
        )
        let borrowed = try SessionStart(
            subject: stranger,
            project: .known(ObservedString("infra-scripts")),
            start: own.start
        )
        #expect(DetailFields(burst, session: borrowed, context: Words.context).who.reading(.styled).text
            == "Claude Code")
        let unknown = try SessionStart(subject: own.subject, project: .unknown(.notCovered), start: own.start)
        #expect(DetailFields(burst, session: unknown, context: Words.context).who.reading(.styled).text
            == "Claude Code")
    }

    @Test func `the tool reads as the actor's names read, and tools only counted say how many connections`() throws {
        let agent = try Subjects.registered("Claude Code")
        func tool(_ tools: [String], leftOut: Int = 0, notKnown: Int = 0, itself: Int? = nil) throws -> String? {
            let burst = try Bursts.make(
                subject: agent,
                destination: Destinations.github(),
                tools: tools,
                subjectItself: itself,
                notKnown: notKnown,
                toolsLeftOut: leftOut
            )
            return DetailFields(burst, session: nil, context: Words.context).tool?.reading(.styled).text
        }
        #expect(try tool(["npx"]) == "npx")
        #expect(try tool(["npx", "curl"]) == "npx and 1 more")
        #expect(try tool(["npx"], leftOut: 4) == "npx and at least 1 more")
        #expect(try tool(["You"]) == "A program named You")
        #expect(try tool([], notKnown: 1, itself: 0) == "Not known")
        #expect(try tool([]) == nil)
        // Tools counted and not named are never read as the actor's own program (R3).
        #expect(try tool([], leftOut: 3, itself: 0) == "Not named · 3 connections")
        #expect(try tool([], leftOut: 1, notKnown: 1, itself: 1) == "Not named · 1 connection")
    }

    @Test func `first seen says new and when for a first contact, and never claims one it does not know`() throws {
        let agent = try Subjects.registered("Claude Code")
        func firstSeen(_ fact: Observed<Bool>) throws -> FirstSeenField {
            try DetailFields(
                Bursts.make(
                    subject: agent,
                    destination: Destinations.github(),
                    first: SampleTime.at(9, 26),
                    newest: SampleTime.at(9, 30),
                    firstContact: fact
                ),
                session: nil,
                context: Words.context
            ).firstSeen
        }
        // At the line's first sighting, never its newest (M12).
        #expect(try firstSeen(.known(true)).text == "New · first seen \(Self.clock(9, 26))")
        #expect(try firstSeen(.known(false)).text == "Seen before")
        #expect(try firstSeen(.unknown(.notReported)).text == "Not known")
        #expect(try firstSeen(.unknown(.notCovered)).text == "Not known")
        // The case beside the text, so the table never reads the text (R8).
        #expect(try firstSeen(.known(true)).kind == .new)
        #expect(try firstSeen(.known(false)).kind == .seenBefore)
        #expect(try firstSeen(.unknown(.notReported)).kind == .notKnown)
    }
}
