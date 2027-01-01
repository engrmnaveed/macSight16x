// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
@testable import SightExplain
@testable import SightFlows
import SightNet
import Testing

/// What a page is told of one stored connection, and which it is not told of.
struct StoredConnectionTests {
    private static let filter = ProviderCapabilities.contentFilter(watchOnly: true)
    private static let root = SessionRoot(
        process: ProcessKey(pid: 4000, startMicroseconds: 1_796_760_000_000_000),
        agent: AgentKey(rawValue: "example-agent"),
        rule: .codeSignature
    )

    /// The page of a day with one connection, first seen at 10 and read through 100.
    private static func page(
        _ maker: MadeDay.Maker = .program(1),
        to facts: MadeFacts = MadeFacts(),
        by source: ProviderCapabilities = .sampling,
        names: DayNames = .made,
        _ change: (inout MadeDay, FlowRunID) throws -> Void = { _, _ in }
    ) async throws -> DayPage {
        var day = MadeDay()
        let run = try day.open(source, at: 0)
        try day.add(1, by: maker, to: facts, in: run, at: 10)
        try day.read(run, through: 100)
        try change(&day, run)
        var page = DayPage(over: DayStore(day), names: names)
        try await page.read(at: 100)
        return page
    }

    private static func told(
        _ maker: MadeDay.Maker = .program(1),
        to facts: MadeFacts = MadeFacts(),
        by source: ProviderCapabilities = .sampling,
        names: DayNames = .made
    ) async throws -> ConnectionActivity {
        try #require(await page(maker, to: facts, by: source, names: names).records.last)
    }

    // MARK: - What a source cannot know

    /// A page shows a name it is given, so a stored connection with a name of a day whose source has none is a mistake
    /// somewhere, and is refused and counted, and never shown. The same goes for every other fact.
    @Test(arguments: [
        MadeFacts(hostName: .known(ObservedHostName(name: ObservedString("example.com"), source: .dnsAnswer))),
        MadeFacts(hostName: .unknown(.notReported)),
        MadeFacts(bytes: .known(ByteCounts(sent: 1, received: 1))),
        MadeFacts(firstSeenIsStart: true),
    ])
    func `a connection that says what its source cannot know is not told of`(facts: MadeFacts) async throws {
        let page = try await Self.page(to: facts)
        #expect(page.records.isEmpty)
        #expect(page.latest?.unreadable == 1)
        // It stays out though it changes, and is counted once.
        #expect(page.books == 1)
    }

    @Test func `what a source that looks cannot know reads as not covered`() async throws {
        let record = try await Self.told()
        #expect(record.bytes == .unknown(.notCovered))
        #expect(record.firstContact.forActor == .unknown(.notCovered))
        #expect(record.firstContact.forMac == .unknown(.notCovered))
        #expect(record.destination.naming
            == .address(.ipv4(203, 0, 113, 7), nameUnknown: .notCovered))
        #expect(record.interval == .seconds(5))
        #expect(record.lastSeen == Clock.at(100))
        #expect(record.verdict == nil && record.reason == nil && record.hold == nil)
    }

    @Test func `what an exact source did not say reads as not reported`() async throws {
        let record = try await Self.told(by: Self.filter)
        #expect(record.bytes == .known(ByteCounts(sent: 0, received: 0)))
        #expect(record.firstContact.forActor == .known(true) && record.firstContact.forMac == .known(false))
        #expect(record.destination.naming == .address(.ipv4(203, 0, 113, 7), nameUnknown: .notReported))
        #expect(record.interval == nil)
        // It is told of what happens, and hears nothing of a connection that only stays open.
        #expect(record.lastSeen == Clock.at(10))
        #expect(record.firstSeenIsStart)
    }

    // MARK: - Where it went

    /// Only a name tied to the address names the place. One that the program gave goes beside the address.
    @Test func `a name is a host's or a claim, by where it came from`() async throws {
        let name = ObservedString("host.example")
        let bound = try await Self.told(
            to: MadeFacts(hostName: .known(ObservedHostName(name: name, source: .flow))), by: Self.filter
        )
        guard case let .host(host) = bound.destination.naming else {
            Issue.record("A bound name names the place")
            return
        }
        #expect(host.host == HostName(name) && host.source == .flow)
        #expect(bound.destination.claim == nil)

        for source in [NameSource.dnsAnswer, .tlsClientHello] {
            let claimed = try await Self.told(
                to: MadeFacts(hostName: .known(ObservedHostName(name: name, source: source))), by: Self.filter
            )
            #expect(claimed.destination.naming == .address(.ipv4(203, 0, 113, 7), nameUnknown: .notReported))
            #expect(claimed.destination.claim?.host == HostName(name))
            #expect(claimed.destination.claim?.source == source)
        }
    }

    /// A service is found by a name tied to the address, and the names are given as the day is read.
    @Test func `a host that is a service's reads as the service`() async throws {
        let name = ObservedHostName(name: ObservedString("api.code.example"), source: .flow)
        let record = try await Self.told(
            to: MadeFacts(hostName: .known(name)), by: Self.filter, names: .made(services: KnowledgeFixture.read())
        )
        guard case let .service(key, _, host) = record.destination.naming else {
            Issue.record("A listed host names its service")
            return
        }
        #expect(key.rawValue == "example-code-host")
        guard case let .known(bound) = host else {
            Issue.record("The name that led to the service is known")
            return
        }
        #expect(bound.host == HostName(name.name))
    }

    @Test func `a port of this Mac reads as this Mac's`() async throws {
        let known = try await Self.told(to: .thisMac(port: 8080))
        #expect(known.destination.naming == .thisMac(name: nil, port: .known(8080)))
        // Which side opened it is not known, and neither is its port on this side.
        var facts = MadeFacts.thisMac(port: 51234)
        facts.local = .unknown(.notReported)
        facts.direction = .known(.inbound)
        let unknown = try await Self.told(to: facts)
        #expect(unknown.destination.naming == .thisMac(name: nil, port: .unknown(.notReported)))
    }

    @Test func `a connection whose source did not say where it went is counted, not told of`() async throws {
        let page = try await Self.page(to: MadeFacts(remote: .unknown(.notReported)))
        #expect(page.records.isEmpty && page.latest?.unreadable == 1)
    }

    /// "Not kept" says a browser's only where Sight knows that a listed browser connected.
    @Test func `a place that is not kept is a browser's only where that is known`() async throws {
        let browser = try await Self.told(.browser, to: .notKept)
        #expect(browser.destination == .ofBrowser)
        #expect(browser.remote == .unknown(.notReported))
        // Whether it was new there is not said either, and not because the source has no names.
        #expect(browser.firstContact.forActor == .unknown(.notReported))
        #expect(browser.firstContact.forMac == .unknown(.notReported))
        let other = try await Self.told(.program(1), to: .notKept)
        #expect(other.destination == .notKept)
        let session = try await Self.told(.agent(Self.root), to: .notKept)
        #expect(session.destination == .notKept)
    }

    /// Where the program of a session is on the list, that no place of it is there is Sight's doing, and the page is
    /// told so. It is as true of one whose place the store has still.
    @Test(arguments: [MadeFacts.notKept, .address(1)])
    func `a place of a session that Sight treats as a browser is one it doesn't keep`(facts: MadeFacts) async throws {
        let page = try await Self.page(.browsersAgent(Self.root), to: facts)
        let record = try #require(page.records.last)
        #expect(record.subject.kind == .agent && record.subject.session != nil)
        #expect(record.destination == .ofBrowsersSession)
        #expect(record.remote == .unknown(.notReported))
        let day = page.ledger(at: 100)
        let program = try #require(LedgerByProgram(day).programs.first)
        #expect(ProgramRow(program, of: day, context: LedgerWords.context).notes.map(\.text)
            == ["Sight treats “Stored Agent” as a browser and doesn't keep what it's connected to."])
    }

    /// A page lists no address for a program that has a browser's connection. The program that connects for an app's
    /// web view is listed among the browsers, and the app is none: its own servers stand beside the one that was not
    /// kept.
    @Test func `a web view in an app is not kept, and the app's own servers are listed`() async throws {
        let page = try await Self.page(.mail(webView: false), to: .address(1)) { day, run in
            try day.add(2, by: .mail(webView: false), to: .address(2), in: run, at: 20)
            try day.add(3, by: .mail(webView: true), to: .notKept, in: run, at: 30)
        }
        let latest = [1, 2, 3].map { page.records(of: $0).last }
        #expect(latest.map { $0?.destination.naming } == [
            .address(.ipv4(198, 51, 100, 1), nameUnknown: .notCovered),
            .address(.ipv4(198, 51, 100, 2), nameUnknown: .notCovered), .notKept,
        ])
        #expect(latest.last??.destination == .ofWebView)
        #expect(Set(latest.map { $0?.subject.id }).count == 1)
        let ledger = page.ledger(at: 100)
        #expect(ledger.entries.map(\.destination.isOfBrowser) == [false, false, false])
        #expect(ledger.entries.map { $0.kept == nil } == [false, false, true])
        #expect(ledger.entries.map(\.connections.number) == [1, 1, 1])
        let programs = LedgerByProgram(ledger).programs
        #expect(programs.map(\.placeCount) == [2])
        #expect(programs.map(\.ofBrowser) == [0])
        let program = try #require(programs.first)
        let row = ProgramRow(program, of: ledger, context: LedgerWords.context)
        #expect(row.notes.map(\.text) == [Self.webPage])
    }

    private static let webPage = "This may be a web page, so Sight doesn't keep what it was connected to."

    @Test(arguments: [MadeFacts.notKept, .address(1)])
    func `only the web helper's connections give the web page explanation`(facts: MadeFacts) async throws {
        let mail = MadeDay.Maker.mail(webView: true)
        let page = try await Self.page(mail, to: facts) { day, run in
            try day.add(2, by: .program(1), to: .notKept, in: run, at: 20)
        }
        let ledger = page.ledger(at: 100)
        let rows = ledger.entries.map { DestinationRow($0, context: LedgerWords.context) }
        let other = "Sight couldn't keep what this was connected to."
        #expect(rows.map(\.group) == [.notKept, .notKept])
        #expect(rows.map { $0.detail?.sentence.text } == [Self.webPage, other])
        let programs = LedgerByProgram(ledger).programs.map { ProgramRow($0, of: ledger, context: LedgerWords.context) }
        #expect(programs.map { $0.title?.text } == ["Not kept", "Not kept"])
        #expect(programs.map { $0.notes.map(\.text) } == [[Self.webPage], [other]])
    }
}

// MARK: - Who made it

extension StoredConnectionTests {
    @Test func `a program has the name that was stored with it`() async throws {
        let subject = try await Self.told().subject
        #expect(subject.name == .observed(ObservedString("tool-1")))
        #expect(subject.kind == .program)
        #expect(subject.basis.strength == .observed && subject.basis.rule == nil)
        #expect(subject.session == nil)
    }

    /// An agent goes by the registry in use, and by the name stored with it where that does not list it any more.
    @Test func `an agent has the registry's name, or the one that was stored`() async throws {
        let stored = try await Self.told(.agent(Self.root)).subject
        #expect(stored.name == .observed(ObservedString("Stored Agent")))
        #expect(stored.kind == .agent && stored.session != nil)
        #expect(stored.basis.rule == nil && stored.basis.sessionRootRunning == .known(true))

        let entry = try #require(BundledRegistry.registry?.entries.first { $0.kind == .agent })
        let root = SessionRoot(process: Self.root.process, agent: entry.key, rule: .codeSignature)
        let listed = try await Self.told(.agent(root), names: .made(agents: [entry])).subject
        #expect(listed.name == .registered(entry))
        #expect(listed.basis.rule == .codeSignature)
    }

    /// The registry's name goes with the rule that recognized the agent. Where its row does not say which that was, no
    /// rule is told, and the agent has the name that was stored.
    @Test(arguments: [true, false])
    func `an agent whose rule is not known is told without one`(isRuleKnown: Bool) throws {
        let entry = try #require(BundledRegistry.registry?.entries.first { $0.kind == .agent })
        let maker = MadeDay.Maker.agent(SessionRoot(
            process: Self.root.process, agent: entry.key, rule: .executablePath
        ))
        var day = MadeDay()
        let run = try day.open(at: 0)
        try day.add(1, by: maker, in: run, at: 10)
        let row = try #require(day.rows[MadeDay.id(1)]).record
        let record = try FlowRecord(
            revision: 1, run: run, facts: row.facts, actorID: row.actorID, sessionID: row.sessionID,
            attribution: FlowAttribution.made(maker, isRuleKnown: isRuleKnown), destination: row.destination,
            firstContact: row.firstContact
        )
        let subject = try Subject.stored(record, account: .person, names: .made(agents: [entry]))
        #expect(subject.basis.rule == (isRuleKnown ? .executablePath : nil))
        #expect(subject.name == (isRuleKnown ? .registered(entry) : .observed(ObservedString("Stored Agent"))))
        #expect(subject.kind == .agent && subject.session != nil)
    }

    /// The join says what it could not see. An answer made without it names nothing for certain.
    @Test(arguments: [
        (.provisional, .incomplete), (.insideProcessGap, .incomplete), (.afterWait, .incomplete),
        (.mayHaveLostSession, .incomplete), (.revised, .observed), ([], .observed),
    ] as [(JoinFlags, AttributionStrength)])
    func `an answer made without all it needs is a weak one`(
        flags: JoinFlags,
        strength: AttributionStrength
    ) throws {
        var day = MadeDay()
        let run = try day.open(at: 0)
        try day.add(1, in: run, at: 10)
        let row = try #require(day.rows[MadeDay.id(1)])
        let record = try FlowRecord(
            revision: 1, run: run, facts: row.record.facts, actorID: row.record.actorID, sessionID: nil,
            attribution: FlowAttribution.made(.program(1), joinFlags: flags), destination: row.record.destination,
            firstContact: row.record.firstContact
        )
        #expect(try Subject.stored(record, account: .person, names: .made).basis.strength == strength)
    }

    // MARK: - Until when it was open

    /// Of a connection that ended inside a gap nobody saw the end. A source that looks saw it last at a look. One that
    /// is told of each would have been told of its end until the gap began.
    @Test func `one that ended inside a gap was open until the gap began, where that is known`() async throws {
        let looked = try await Self.page { day, run in
            try day.gap(100, 200)
            try day.end(1, lastSeen: 60, at: 200, isInsideGap: true)
            try day.read(run, through: 200)
        }
        #expect(looked.records.last?.lastSeen == Clock.at(60))
        #expect(looked.records.last?.end == ConnectionEnd(time: Clock.at(200), isExact: false))

        let told = try await Self.page(by: Self.filter) { day, run in
            // Two gaps with nothing between them are one time, as when Sight was held up as it started.
            try day.gap(100, 150, of: .contentFilter)
            try day.gap(150, 200, .known(.notLooking), of: .contentFilter)
            try day.end(1, lastSeen: 10, at: 200, isInsideGap: true)
            try day.read(run, through: 200)
        }
        #expect(told.records.last?.lastSeen == Clock.at(100))
        #expect(told.records.last?.bytes == .unknown(.notReported))
    }

    /// What a later look found cannot be told yet when something else it saw is not stored. The looks that were read
    /// saw the connection open.
    @Test func `one that ended after the day was read is open until then`() async throws {
        let looked = try await Self.page { day, run in
            try day.end(1, lastSeen: 105, at: 110)
            try day.read(run, through: 100, look: 110)
        }
        #expect(looked.records.map(\.lastSeen) == [Clock.at(10), Clock.at(100)])
        #expect(looked.records.allSatisfy { $0.end == nil } && looked.readThrough == 100)

        // A source that is told of each connection reports a change, and none has come by then.
        let told = try await Self.page(by: Self.filter) { day, run in
            try day.end(1, lastSeen: 105, at: 110)
            try day.read(run, through: 100)
        }
        #expect(told.records.map(\.lastSeen) == [Clock.at(10)] && told.records.last?.end == nil)
    }

    /// The first word on a connection is what was known then.
    @Test func `a connection is told of as it was first seen, and then as it stands`() async throws {
        let page = try await Self.page(by: Self.filter) { day, _ in
            try day.change(1) { try $0.with(lastSeen: Clock.at(50), bytes: .known(ByteCounts(sent: 5, received: 6))) }
        }
        #expect(page.records.map(\.lastSeen) == [Clock.at(10), Clock.at(50)])
        #expect(page.records.map(\.bytes) == [.unknown(.notReported), .known(ByteCounts(sent: 5, received: 6))])
        #expect(page.records.allSatisfy { $0.end == nil })
    }
}
