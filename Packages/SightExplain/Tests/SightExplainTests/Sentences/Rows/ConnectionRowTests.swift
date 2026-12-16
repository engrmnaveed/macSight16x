// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import SightPolicy
import Testing

/// The 4× row's cells (B4): the sample day's rows as the grouper makes them, and each rule of the Destination, Sent,
/// Received and Verdict cells and of the detail strip, with a burst made to reach it.
struct ConnectionRowTests {
    /// A row's cells in one line, in the styled reading, to compare whole.
    static func cells(_ row: ConnectionRow) -> String {
        let destination = row.destination.title.reading(.styled).text + " / "
            + (row.destination.detail?.reading(.styled).text ?? "-")
        let detail = "Who " + row.detail.who.reading(.styled).text
            + " | Tool " + (row.detail.tool?.reading(.styled).text ?? "-")
            + " | Host " + (row.detail.host?.reading(.styled).text ?? "-")
            + " | " + row.detail.firstSeen
        return [destination, row.sent.text, row.received.text, row.verdict.text, detail].joined(separator: " | ")
    }

    /// A time of the sample day as the formatter shows it ("9:26 AM", with the system's narrow space before "AM").
    static func clock(_ hour: Int, _ minute: Int) -> String {
        Words.context.formatter.clockTime(SampleTime.at(hour, minute))
    }

    static func row(_ burst: Burst, session: SessionStart? = nil) throws -> ConnectionRow {
        try #require(ConnectionRow(burst, session: session, context: Words.context))
    }

    @Test func `the sample day's rows at 10:02 read as B4's cells, in the guide's numbers`() throws {
        let day = try SampleDay()
        let bursts = day.bursts(through: SampleTime.now).sorted { $0.firstSighting.time > $1.firstSighting.time }
        let rows = try bursts.map { burst in
            let session = day.starts.first { $0.subject.session == burst.subject.session }
            return try SampleDayBurstsTests.minute(burst.firstSighting.time) + " " + Self.cells(Self.row(
                burst,
                session: session
            ))
        }
        // The fixture states no verdict for a pass, so its flowing rows read "Seen only" where B4 has "In scope" (the
        // next test gives them the demo's verdicts). Sizes follow copy guide §7 ("4.0 KB", "0 bytes"), not the frame.
        #expect(rows == [
            "10:01 Anthropic / api.anthropic.com | Not known yet | Not known yet | Seen only | "
                + "Who Claude Code · acme-api | Tool - | Host api.anthropic.com | Seen before",
            "09:58 GitHub / github.com | 4.0 KB | 4.1 MB | Seen only | "
                + "Who Cursor · storefront-web | Tool - | Host github.com | Seen before",
            "09:40 Not recognized / files.drop.example | 0 bytes | 0 bytes | Stopped by you | "
                +
                "Who Claude Code · acme-api | Tool curl | Host files.drop.example | New · first seen \(Self.clock(9, 40))",
            "09:31 GitHub / api.github.com | 2.1 MB | 38 KB | Seen only | "
                + "Who Claude Code · acme-api | Tool - | Host api.github.com | Seen before",
            "09:26 Toolchain telemetry / telemetry.toolchain.example | 8.0 KB | 2.0 KB | New | "
                +
                "Who Claude Code · acme-api | Tool npx | Host telemetry.toolchain.example | New · first seen \(Self.clock(9, 26))",
            "09:14 npm / registry.npmjs.org | 120 KB | 38 MB | Seen only | "
                + "Who Claude Code · acme-api | Tool npm | Host registry.npmjs.org | Seen before",
            "03:10 Telegram / api.telegram.org | Not known | Not known | Seen only | "
                + "Who OpenClaw | Tool - | Host api.telegram.org | Seen before",
            "03:10 Gmail / mail.google.com | Not known | Not known | Seen only | "
                + "Who OpenClaw | Tool - | Host mail.google.com | Seen before",
        ])
    }

    @Test func `with the demo's verdicts, an agent's passes read In scope and its note New, as B4 shows`() throws {
        let agent = try Subjects.registered("Claude Code")
        let inScope = Burst.Decisions(passedInScope: 1, passedOtherwise: 0, noted: 0, heldOrStopped: 0, notDecided: 0)
        let noted = Burst.Decisions(passedInScope: 0, passedOtherwise: 0, noted: 1, heldOrStopped: 0, notDecided: 0)
        let github = try Destinations.github()
        #expect(try Self.row(Bursts.make(subject: agent, destination: github, decisions: inScope)).verdict.text
            == "In scope")
        let telemetry = try Destinations.telemetry()
        let new = Bursts.make(subject: agent, destination: telemetry, firstContact: .known(true), decisions: noted)
        #expect(try Self.row(new).verdict.text == "New")
    }

    // MARK: The verdict word

    static func decisions(
        inScope: Int = 0,
        otherwise: Int = 0,
        noted: Int = 0,
        strict: Int = 0,
        none: Int = 0
    ) -> Burst.Decisions {
        Burst.Decisions(
            passedInScope: inScope,
            passedOtherwise: otherwise,
            noted: noted,
            heldOrStopped: strict,
            notDecided: none
        )
    }

    @Test func `a flowing line's word is the strictest its connections earn, and for passes one true of all`() throws {
        let agent = try Subjects.registered("Claude Code")
        let github = try Destinations.github()
        func word(_ decisions: Burst.Decisions, firstContact: Observed<Bool> = .known(false)) -> String? {
            let connections = decisions.passedInScope + decisions.passedOtherwise + decisions.noted
                + decisions.heldOrStopped + decisions.notDecided
            return VerdictWord(Bursts.make(
                subject: agent,
                destination: github,
                connections: connections,
                firstContact: firstContact,
                decisions: decisions
            ))?.text
        }
        #expect(word(Self.decisions(inScope: 3)) == "In scope")
        #expect(word(Self.decisions(inScope: 2, otherwise: 1)) == "Allowed")
        #expect(word(Self.decisions(otherwise: 1)) == "Allowed")
        #expect(word(Self.decisions(inScope: 1, none: 1)) == "Seen only")
        #expect(word(Self.decisions(none: 2)) == "Seen only")
        #expect(word(Self.decisions(inScope: 1, noted: 1, none: 1), firstContact: .known(true)) == "New")
        #expect(word(Self.decisions(noted: 1), firstContact: .known(false)) == "Noted")
        #expect(word(Self.decisions(noted: 1), firstContact: .unknown(.notCovered)) == "Noted")
        #expect(word(Self.decisions(noted: 1, strict: 1), firstContact: .known(true)) == "Held")
        // A first contact that nothing noted is not "New" in the Verdict column: the strip's First seen says it.
        #expect(word(Self.decisions(inScope: 1), firstContact: .known(true)) == "In scope")
        #expect(VerdictWord(Bursts.make(subject: agent, destination: github, connections: 0)) == nil)
    }

    @Test(arguments: [
        (HoldFacts.Outcome.waiting, "Held"),
        (.keptStoppedByYou, "Stopped by you"),
        (.stoppedAtTimeout, "Stopped"),
        (.allowedOnce, "Allowed"),
        (.allowedForSession, "Allowed"),
        (.addedToScope, "Allowed"),
    ])
    func `a held line's word follows its hold, whatever its connections' counts`(
        _ outcome: HoldFacts.Outcome,
        _ expected: String
    ) throws {
        let agent = try Subjects.registered("Claude Code")
        for connections in [0, 1, 3] {
            let burst = try Bursts.make(
                subject: agent,
                destination: Destinations.drop(),
                line: Bursts.hold(outcome),
                connections: connections,
                decisions: Self.decisions(inScope: connections)
            )
            #expect(VerdictWord(burst)?.text == expected)
        }
    }

    @Test func `a stopped line reads Stopped for any reason, and only a stopped line or a hold does`() throws {
        let agent = try Subjects.registered("Codex")
        let address = try Places.address(Destinations.codexAddress)
        for reason in [nil] + ReasonCode.allCases {
            let burst = Bursts.make(subject: agent, destination: address, line: .stopped(reason: reason))
            #expect(VerdictWord(burst) == .stopped)
        }
        #expect(VerdictWord(Bursts.make(
            subject: agent,
            destination: address,
            line: .stopped(reason: nil),
            connections: 0
        )) == nil)
        let flowing = try (0 ... 4).map { strict in
            try VerdictWord(Bursts.make(
                subject: agent,
                destination: Destinations.github(),
                connections: 5,
                decisions: Self.decisions(inScope: 5 - strict - 1, noted: 1, strict: strict)
            ))
        }
        #expect(!flowing.contains(.stopped) && !flowing.contains(.stoppedByYou))
        #expect(VerdictWord.notAConnection.text == "Not a connection")
    }

    @Test func `the grouper counts each connection's decision by its latest record`() throws {
        let agent = try Subjects.registered("Claude Code")
        let github = try Places.service("github", host: "api.github.com")
        let first = ConnectionID()
        let second = ConnectionID()
        var grouper = BurstGrouper()
        _ = try grouper.apply([
            SampleDay.record(id: first, agent, github, from: Clock.at(0), verdict: .pass, reason: .inScope),
            SampleDay.record(id: second, agent, github, from: Clock.at(1), verdict: nil),
            SampleDay.record(id: first, agent, github, from: Clock.at(0), seen: Clock.at(2), verdict: .note),
            Marks.watermark(3),
        ])
        let burst = try #require(grouper.bursts.first)
        #expect(burst.decisions == Self.decisions(noted: 1, none: 1))
        #expect(VerdictWord(burst) == .noted)
    }

    // MARK: Sent and Received

    @Test func `an amount is exact when known, at least for a hold with a gap inside, and otherwise not known`() throws {
        let agent = try Subjects.registered("Claude Code")
        let github = try Destinations.github()
        let formatter = Words.context.formatter
        func cells(_ burst: Burst) -> [String] {
            [AmountCell.sent(burst, formatter: formatter).text, AmountCell.received(burst, formatter: formatter).text]
        }
        #expect(cells(Bursts.make(subject: agent, destination: github)) == ["2.1 MB", "38 KB"])
        let nothing = Observed.known(ByteCounts(sent: 0, received: 0))
        #expect(cells(Bursts.make(subject: agent, destination: github, bytes: nothing)) == ["0 bytes", "0 bytes"])
        let open = Bursts.make(subject: agent, destination: github, bytes: .unknown(.notReported), open: 1)
        #expect(cells(open) == ["Not known yet", "Not known yet"])
        #expect(AmountCell.sent(open, formatter: formatter).kind == .notKnownYet)
        for reason in [UnknownReason.notReported, .notCovered] {
            #expect(cells(Bursts.make(subject: agent, destination: github, bytes: .unknown(reason)))
                == ["Not known", "Not known"])
        }
        let past = Observed.known(ByteCounts(sent: UInt64.max, received: 1))
        #expect(cells(Bursts.make(subject: agent, destination: github, bytes: past)) == ["Not known", "1 byte"])
        let gap = try Bursts.make(
            subject: agent,
            destination: Destinations.drop(),
            line: Bursts.hold(.keptStoppedByYou, gapInside: true),
            bytes: .known(ByteCounts(sent: 1_200_000, received: 0))
        )
        #expect(cells(gap) == ["At least 1.2 MB", "At least 0 bytes"])
        #expect(AmountCell.sent(gap, formatter: formatter).kind == .atLeast)
        let whole = try Bursts.make(
            subject: agent,
            destination: Destinations.drop(),
            line: Bursts.hold(.keptStoppedByYou),
            bytes: .known(ByteCounts(sent: 0, received: 0))
        )
        #expect(cells(whole) == ["0 bytes", "0 bytes"])
    }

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
    }

    // MARK: The detail strip

    @Test func `who names the project only from the burst's own session, and the tool as the actor's names read`(
    ) throws {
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
        let unknown = try SessionStart(subject: own.subject, project: .unknown(.notCovered), start: own.start)
        #expect(DetailFields(burst, session: unknown, context: Words.context).who.reading(.styled).text
            == "Claude Code")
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
    }

    @Test func `first seen says new and when for a first contact, and never claims one it does not know`() throws {
        let agent = try Subjects.registered("Claude Code")
        func firstSeen(_ fact: Observed<Bool>) throws -> String {
            try DetailFields(
                Bursts.make(
                    subject: agent,
                    destination: Destinations.github(),
                    first: SampleTime.at(9, 26),
                    firstContact: fact
                ),
                session: nil,
                context: Words.context
            ).firstSeen
        }
        #expect(try firstSeen(.known(true)) == "New · first seen \(Self.clock(9, 26))")
        #expect(try firstSeen(.known(false)) == "Seen before")
        #expect(try firstSeen(.unknown(.notReported)) == "Not known")
        #expect(try firstSeen(.unknown(.notCovered)) == "Not known")
    }
}
