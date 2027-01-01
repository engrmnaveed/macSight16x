// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
@testable import SightExplain
@testable import SightFlows
import SightNet
@testable import SightStore
import Testing

/// The process row holds the first program even after exec. Check the words from the file, including when
/// the connection made by the first program is no longer part of the day.
@Suite(.timeLimit(.minutes(10)))
struct StoredDayAppTests {
    private let entry: RegistryEntry
    private let signed: SigningIdentity
    private let names: DayNames
    private let context = PageWords.context

    init() throws {
        let registry = try #require(LivedSampleDay.registry)
        names = DayNames(agents: registry.entries, browsers: Made.unrelated)
        entry = try #require(registry.entries.first { $0.name.untrusted == "Cursor" })
        signed = try #require(entry.rules.compactMap { rule -> SigningIdentity? in
            guard case let .codeSignature(team, identifier) = rule else { return nil }
            return Made.signing(identifier.untrusted, team: team.untrusted)
        }.first)
    }

    private func attribution(_ signing: FlowFact<SigningIdentity>) throws -> FlowAttribution {
        let bundle = "/Applications/Cursor.app"
        let process = try FlowProcess(
            key: Made.processKey(5001), path: .known(ObservedString(bundle + "/Contents/MacOS/Cursor")),
            name: .known(ObservedString("Cursor")), signing: signing,
            parent: .unknown(.notReported), account: .known(.person)
        )
        return try Made.app(bundle, process: process)
    }

    private func page(_ store: FlowStore) -> ToldPage {
        ToldPage(StoredDays(store: store, sources: [.sampling], names: names) { moment in
            moment < Made.time(86400) ? Made.time(0) : Made.time(86400)
        })
    }

    @Test func `the first program's signature cannot name its replacement before or after midnight`() async throws {
        let fixture = try await FlowStoreFixture.make()
        var first = try MadeFlow.seen(1, at: 86360, attribution(.known(signed)))
        try await fixture.write(first.opened(fixture.looks))
        try await fixture.look(at: 86365)
        var open = page(fixture.store)
        try await open.read(at: Made.time(86365))
        try check(open, at: 86365, registered: true)

        var other = signed
        other.teamIdentifier = ObservedString("EXAMPLETM1")
        let second = try MadeFlow.seen(2, at: 86380, attribution(.known(other)))
        first.end = try FlowEnd(time: Made.time(86370), isExact: false, isInsideGap: false)
        try await fixture.write(first.updated(), second.opened(fixture.looks))
        try await fixture.look(at: 86390)
        let joined = try await fixture.record(second)
        #expect(joined.attribution.process?.signing == .known(signed))
        #expect(joined.facts.isFarEndNotKept)
        try await open.read(at: Made.time(86390))
        #expect(open.connections.first { $0.id == first.id }?.subject.name == .registered(entry))
        try check(open, at: 86390, registered: false)

        try await fixture.look(at: 86410)
        try await open.read(at: Made.time(86410))
        #expect(Set(open.connections.map(\.id)) == [second.id])
        try check(open, at: 86410, registered: false)
    }

    @Test(arguments: [true, false])
    func `a restart preserves a confirmed name only where the writer could keep the destination`(
        withheld: Bool
    ) async throws {
        let fixture = try await FlowStoreFixture.make()
        let flow = try MadeFlow.seen(1, at: 5, attribution(.known(signed)))
        try await fixture.write(flow.opened(fixture.looks, farEndNotKept: withheld))
        try await fixture.look(at: 15)
        var before = page(fixture.store)
        try await before.read(at: Made.time(15))
        try check(before, at: 15, registered: !withheld)

        let file = fixture.flows.database.url
        #expect(fixture.flows.database.close())
        let database = try await SightDatabase.open(at: file)
        defer { database.close() }
        let store = FlowStore(database: database)
        try await store.scrubFarEnds(of: Made.unrelated)
        var after = page(store)
        try await after.read(at: Made.time(15))
        let subject = try #require(after.connections.first).subject
        #expect(subject.name == (withheld ? .observed(ObservedString("Cursor")) : .registered(entry)))
    }

    /// The newest connection supplies the 1× line Now takes and Activity's lines or Actor column. The lists
    /// count all of the day's connections, including any that a different program at the same location made.
    private func check(_ page: ToldPage, at second: Double, registered: Bool) throws {
        let now = Made.time(second)
        let start = Made.time(second < 86400 ? 0 : 86400)
        let seen = ProviderCapabilities.sampling
        let today = ActorsToday(
            page.inputs, dayStart: start, connections: .seen(seen.coverage, areDecided: seen.canEnforce), at: now
        )
        let mark = try #require(today.watermark)
        let expected = registered ? "Cursor" : "A program named Cursor"
        let bursts = BurstGrouper.group(page.inputs)
        for depth in Depth.allCases {
            let lines = ConnectionTimeline.lines(
                of: bursts, at: mark, depth: depth, context: context, verb: PageWords.verb(page.inputs)
            )
            let line = try #require(lines.first)
            let burst = try #require(bursts.first { line.bursts.contains($0.id) })
            let words = depth == .detail ? Sentence.connectionActor(burst, context: context) : line.sentence
            for kind in SentenceReading.Kind.allCases {
                let reading = words.reading(kind)
                #expect(depth == .detail ? reading.text == expected : reading.text.hasPrefix(expected + " "))
                #expect(reading.names.first?.origin == (registered ? .dataFile : .observed))
            }
        }
        let glance = try #require(AlsoOnline(today, followsRows: false, isOffline: false, context: context))
        let online = try #require(glance.programs.first)
        let ledger = PageWords(dayStart: start, mark: mark, source: seen).ledger(page.inputs)
        let program = try #require(LedgerByProgram(ledger).programs.first)
        let row = ProgramRow(program, of: ledger, context: context)
        #expect(row.name.text == expected && online.name.text == expected)
        #expect(row.hasAgentInside == registered && online.hasAgentInside == registered)
        #expect(row.notes.contains { $0.text.contains("Cursor's own agent") } == registered)
    }
}
