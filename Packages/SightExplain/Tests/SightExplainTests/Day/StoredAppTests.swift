// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightActorsSessions
import SightCore
@testable import SightExplain
@testable import SightFlows
import SightNet
import Testing

/// What can give an app the registry's name on a stored day. The same evidence reaches a connection and a host by
/// different routes. Neither may lend the other its name.
@Suite(.timeLimit(.minutes(20)))
struct StoredAppTests {
    private let context = AgentsWords.context
    private let entry: RegistryEntry
    private let signed: SigningIdentity
    private let names: DayNames
    private static let bundle = "/Applications/Cursor.app"

    init() throws {
        let registry = try #require(BundledRegistry.registry)
        names = .made(agents: registry.entries)
        entry = try BundledRegistry.entry(named: "Cursor")
        signed = try Self.signature(of: entry)
    }

    private static func signature(of entry: RegistryEntry) throws -> SigningIdentity {
        try #require(entry.rules.compactMap { rule -> SigningIdentity? in
            guard case let .codeSignature(team, identifier) = rule else { return nil }
            return SigningIdentity(
                signingIdentifier: identifier, teamIdentifier: team, isPlatformBinary: false,
                isAdHoc: false, validity: .anchoredToApple
            )
        }.first)
    }

    enum Evidence: CaseIterable {
        case confirmed, otherSigner, otherProgram, unanchored, invalid, unchecked, adHoc, unread, unsigned, agent
    }

    private func signing(_ evidence: Evidence) throws -> FlowFact<SigningIdentity> {
        var result = signed
        switch evidence {
        case .confirmed: break
        case .otherSigner: result.teamIdentifier = ObservedString("EXAMPLETM1")
        case .otherProgram: result.signingIdentifier = ObservedString("com.example.other")
        case .unanchored: result.validity = .validWithoutAppleAnchor
        case .invalid: result.validity = .invalid
        case .unchecked: result.validity = .notChecked
        case .adHoc: result.isAdHoc = true
        case .unread: return .unknown(.notReported)
        case .unsigned: return .known(.ofNobody)
        case .agent: return try .known(Self.signature(of: BundledRegistry.entry(named: "Claude Code")))
        }
        return .known(result)
    }

    private func day(
        _ signing: FlowFact<SigningIdentity>, bundle: String = Self.bundle, program: String? = nil
    ) throws -> MadeDay {
        var day = MadeDay()
        let run = try day.open(at: 0, streamOffset: SessionsGoingOnTests.offset)
        let path = program ?? bundle + "/Contents/MacOS/Cursor"
        let app = MadeDay.Maker.app(bundle: bundle, path: path, signing: signing)
        try day.add(1, by: app, in: run, at: 10)
        try day.read(run, through: 100)
        return day
    }

    /// Activity at every depth, including the lines Now takes at 1×, and the same program in the three lists.
    @Test(arguments: Evidence.allCases)
    func `the program that connected must have the app's checked signature`(_ evidence: Evidence) async throws {
        var page = try DayPage(over: DayStore(day(signing(evidence))), names: names)
        try await page.read(at: 100)
        let today = page.actors(at: 100)
        let app = try #require(today.apps.first)
        let recognized = evidence == .confirmed
        let expected = recognized ? "Cursor" : "A program named Cursor"
        let origin: NameSpan.Origin = recognized ? .dataFile : .observed
        #expect(app.subject.kind == .app && app.subject.session == nil)
        #expect(app.subject.basis.rule == (recognized ? .codeSignature : nil))
        let mark = try #require(today.watermark)
        for depth in Depth.allCases {
            let lines = ConnectionTimeline.lines(
                of: page.bursts, at: mark, depth: depth, context: context, verb: .connected
            )
            let line = try #require(lines.first)
            // At 4× the actor has its own column next to the phrase about the connection.
            let sentence = depth == .detail
                ? try Sentence.connectionActor(#require(page.bursts.first), context: context)
                : line.sentence
            for kind in SentenceReading.Kind.allCases {
                let reading = sentence.reading(kind)
                #expect(depth == .detail ? reading.text == expected : reading.text.hasPrefix(expected + " "))
                #expect(reading.names.first?.origin == origin)
            }
        }
        try checkLists(page, named: expected, marked: recognized)
    }

    private func checkLists(_ page: DayPage, named expected: String, marked: Bool) throws {
        let today = page.actors(at: 100)
        let app = try #require(today.apps.first)
        #expect(today.markedApps.count == (marked ? 1 : 0))
        #expect(today.appsRow.count == (marked ? 0 : 1))
        let online = try #require(AlsoOnline(today, followsRows: false, isOffline: false, context: context))
        let glance = try #require(online.programs.first)
        let ledger = page.ledger(at: 100)
        let program = try #require(LedgerByProgram(ledger).programs.first)
        let network = ProgramRow(program, of: ledger, context: context)
        for name in [Sentence.appName(app, context: context), glance.name, network.name] {
            for kind in SentenceReading.Kind.allCases {
                let reading = name.reading(kind)
                #expect(reading.text == expected)
                #expect(reading.names.map(\.origin) == [marked ? .dataFile : .observed])
                #expect(reading.names.map { String(reading.text[$0.range]) } == ["Cursor"])
            }
        }
        #expect(glance.hasAgentInside == marked && network.hasAgentInside == marked)
        #expect(network.notes.map(\.text) == (marked ? ["This may include what Cursor's own agent connected to."] : []))
        if marked {
            let inside = try #require(today.mark(of: app))
            #expect(Sentence.agentsInside(inside, of: app, context: context).text
                == "Cursor's own agent can't be told apart from the app.")
        }
    }

    /// A host needs no connection of its own, and what the store has of the app at that location can be different.
    @Test(arguments: Evidence.allCases, [true, false])
    func `the session row and page name the host by its own signature while it runs`(
        _ evidence: Evidence, signedRow: Bool
    ) async throws {
        var process = SessionsGoingOnTests.process(Self.bundle + "/Contents/MacOS/Cursor")
        process.signing = try signing(evidence).reading
        let host = HostApp.app(process, bundlePath: ObservedString(Self.bundle))
        let recognized = evidence == .confirmed
        var day = try day(signing(signedRow ? .confirmed : .otherSigner))
        let run = try #require(day.runs.keys.first)
        try KeptDay.add(5, to: &day, in: run, at: 20)
        let kept = try KeptDay(day, AgentsInsideDayTests.word(inside: host), names: names)
        let list = try await ListedDay(kept.reader.read(at: 100), at: Clock.at(100))
        let reading = try #require(await kept.reader.reading(of: KeptDay.id(5), at: Clock.at(100)))
        let page = ListedDay(reading, at: Clock.at(100))
        for source in [list, page] {
            let run = try #require(source.runs.first).run
            let sentence = Sentence.agentPlace(run, context: context)
            for kind in SentenceReading.Kind.allCases {
                let place = sentence.reading(kind)
                #expect(place.text.hasSuffix(recognized ? "Inside Cursor" : "Inside a program named Cursor"))
                #expect(place.names.last?.slot == .tool)
                #expect(place.names.last?.origin == (recognized ? .dataFile : .observed))
            }
        }
        let app = try #require(list.today.markedApps.first)
        let mark = try #require(list.today.mark(of: app))
        #expect(mark.hasOwn == signedRow)
        #expect(mark.running.count == (signedRow && !recognized ? 0 : 1))
        try await kept.engine.say(AgentsInsideDayTests.word(inside: host, hasExited: true))
        let after = try await kept.reader.read(at: 100)
        #expect(after.sessions.map(\.host) == [AgentRun.Host.none])
    }

    @Test func `an app with no agent of its own gets its name alone`() async throws {
        let app = try #require(BundledRegistry.registry?.entries.first { $0.kind == .app && !$0.hasOwnAgent })
        var page = try DayPage(over: DayStore(day(.known(Self.signature(of: app)))), names: names)
        try await page.read(at: 100)
        let today = page.actors(at: 100)
        #expect(today.markedApps.isEmpty)
        #expect(today.appsRow.first?.subject.name == .registered(app))
    }
}

// MARK: - Revisions and changes of names

extension StoredAppTests {
    @Test func `a revision that supplies an app signature retells the burst and totals together`() async throws {
        let store = try DayStore(day(signing(.unread)))
        var page = DayPage(over: store, names: names)
        try await page.read(at: 100)
        try checkLists(page, named: "A program named Cursor", marked: false)
        #expect(page.bursts.map(\.subject.name) == [.observed(ObservedString("Cursor"))])

        let checked = MadeDay.Maker.app(
            bundle: Self.bundle, path: Self.bundle + "/Contents/MacOS/Cursor", signing: .known(signed)
        )
        try await store.change { try $0.change(1, by: checked) }
        try await page.read(at: 100)
        #expect(page.books == 2)
        try checkLists(page, named: "Cursor", marked: true)
        #expect(page.bursts.map(\.subject.name) == [.registered(entry)])
        try await store.change { try $0.change(1, by: checked) }
        try await page.read(at: 100)
        #expect(page.books == 2)
    }

    @Test func `the same day is told again when the registry gains or loses only the app`() async throws {
        let entries = try #require(BundledRegistry.registry).entries
        let without = DayNames.made(agents: entries.filter { $0.key != entry.key })
        var page = try DayPage(over: DayStore(day(.known(signed))), names: without)
        for (index, current) in [without, names, names, without].enumerated() {
            await page.days.change(to: current)
            try await page.read(at: 100)
            let known = index == 1 || index == 2
            try checkLists(page, named: known ? "Cursor" : "A program named Cursor", marked: known)
            #expect(page.books == [1, 2, 2, 3][index])
        }
    }

    private static func editor(named name: String, sequence: Int) throws -> AgentRegistry {
        let file = """
        {"schema":1,"kind":"agents","sequence":\(sequence),"updated":"2026-12-31","agents":[
        {"key":"example-editor","name":"\(name)","vendor":"Example Vendor","kind":"app","surface":"ide",
        "sessionRoot":false,"match":[{"kind":"codeSignature","teamId":"EXAMPLETM1","signingId":"com.example.editor"}],
        "modelHosts":[],"defaultScope":"coding-agent"}]}
        """
        return try AgentRegistry(decoding: Array(file.utf8))
    }

    @Test func `a rename under the same key keeps the old name reserved for an unsigned program`() async throws {
        let bundled = try Self.editor(named: "ExampleEditor", sequence: 1)
        let current = try Self.editor(named: "ExampleStudio", sequence: 2)
        let updated = DayNames.made(agents: current.entries)
        let words = SentenceContext(
            reserved: updated.reservedNames(bundled: bundled), suffixes: context.suffixes, formatter: context.formatter
        )
        let bundle = "/Applications/ExampleEditor.app"
        let path = bundle + "/Contents/MacOS/ExampleEditor"
        let made = try day(.known(.ofNobody), bundle: bundle, program: path)
        var page = DayPage(over: DayStore(made), names: updated)
        try await page.read(at: 100)
        let app = try #require(page.actors(at: 100).apps.first)
        for kind in SentenceReading.Kind.allCases {
            let name = Sentence.appName(app, context: words).reading(kind)
            #expect(name.text == "A program named ExampleEditor")
            #expect(name.names.first?.origin == .observed)
        }
    }

    @Test func `a replacement reserves both sets of names but only its own signatures can grant them`() async throws {
        let bundled = try #require(BundledRegistry.registry)
        let current = try Self.editor(named: "ExampleEditor", sequence: 2)
        let editor = try #require(current.entries.first)
        let updated = DayNames.made(agents: current.entries)
        let words = SentenceContext(
            reserved: updated.reservedNames(bundled: bundled), suffixes: context.suffixes, formatter: context.formatter
        )
        let currentSignature = try Self.signature(of: editor)
        for (folder, signature, granted) in [
            ("Cursor", SigningIdentity.ofNobody, false), ("Cursor", signed, false),
            ("ExampleEditor", .ofNobody, false), ("ExampleEditor", currentSignature, true),
        ] {
            let bundle = "/Applications/\(folder).app"
            var process = SessionsGoingOnTests.process(bundle + "/Contents/MacOS/" + folder)
            process.signing = .known(signature)
            let host = HostApp.app(process, bundlePath: ObservedString(bundle))
            var made = try day(.known(signature), bundle: bundle)
            let run = try #require(made.runs.keys.first)
            try KeptDay.add(5, to: &made, in: run, at: 20)
            let kept = try KeptDay(made, AgentsInsideDayTests.word(inside: host), names: updated)
            let list = try await ListedDay(kept.reader.read(at: 100), at: Clock.at(100))
            let app = try #require(list.today.apps.first)
            let session = try #require(list.runs.first).run
            for kind in SentenceReading.Kind.allCases {
                let name = Sentence.appName(app, context: words).reading(kind)
                let place = Sentence.agentPlace(session, context: words).reading(kind)
                #expect(name.text == (granted ? folder : "A program named " + folder))
                #expect(place.text.hasSuffix((granted ? "Inside " : "Inside a program named ") + folder))
                #expect(name.names.first?.origin == (granted ? .dataFile : .observed))
                #expect(place.names.last?.origin == (granted ? .dataFile : .observed))
            }
        }
    }

    @Test func `the name can change without changing the program and a look alike stays observed`() async throws {
        for folder in ["CURSOR", "Curs\u{043E}r", "Renamed"] {
            let bundle = "/opt/" + folder + ".app"
            for confirmed in [true, false] {
                let made = try day(signing(confirmed ? .confirmed : .unsigned), bundle: bundle)
                var page = DayPage(over: DayStore(made), names: names)
                try await page.read(at: 100)
                let actor = try #require(page.actors(at: 100).apps.first)
                let name = Sentence.appName(actor, context: context).reading()
                #expect(name.names.first?.origin == (confirmed ? .dataFile : .observed))
                if confirmed {
                    #expect(name.text == "Cursor")
                } else {
                    #expect(name.text.hasPrefix("A program named ") == (folder == "CURSOR"))
                    #expect(name.text.contains(folder))
                }
            }
        }
    }

    @Test func `a program's signature cannot name the app that started it`() async throws {
        for path in ["/opt/example/bin/tool", "/Applications/cursor.app/Contents/MacOS/Cursor"] {
            var page = try DayPage(over: DayStore(day(.known(signed), program: path)), names: names)
            try await page.read(at: 100)
            try checkLists(page, named: "A program named Cursor", marked: false)
        }
    }

    /// A location is one actor in the store, even if a different program connects there later. An entry has to
    /// account for every connection an app's name stands over. Each connection still has its own evidence.
    @Test(arguments: [true, false], [true, false])
    func `an app cannot lend its name to a different program at the same location`(
        confirmedFirst: Bool, sameAddress: Bool
    ) async throws {
        let different = try Self.signature(of: BundledRegistry.entry(named: "Visual Studio Code"))
        for other in [FlowFact.known(different), .known(.ofNobody), .unknown(.notReported)] {
            let first = confirmedFirst ? .known(signed) : other
            let last = confirmedFirst ? other : .known(signed)
            var made = try day(first)
            let run = try #require(made.runs.keys.first)
            let second = MadeDay.Maker.app(
                bundle: Self.bundle, path: Self.bundle + "/Contents/MacOS/Cursor", signing: last
            )
            try made.add(2, by: second, to: sameAddress ? MadeFacts() : .address(50), in: run, at: 11)
            var page = DayPage(over: DayStore(made), names: names, partSize: 1)
            try await page.read(at: 100)
            #expect(page.records(of: confirmedFirst ? 1 : 2).first?.subject.name == .registered(entry))
            #expect(page.actors(at: 100).apps.count == 1)
            try checkLists(page, named: "A program named Cursor", marked: false)
            if sameAddress {
                #expect(page.bursts.map(\.subject.name) == [.observed(ObservedString("Cursor"))])
            }
        }
    }
}
