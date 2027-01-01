// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// A day's places turned round: each program once, with everywhere it connected.
struct LedgerByProgramTests {
    typealias Sampled = LedgerSummarySampledTests

    static func byProgram(
        _ records: [Record],
        and others: [BurstGrouper.Input] = [],
        limits: DestinationLedger.Limits = .standard
    ) throws -> LedgerByProgram {
        try LedgerByProgram(Ledgers.day(of: records, and: others, limits: limits))
    }

    /// The last number of each address, in the order of the program's places.
    static func numbers(_ program: LedgerProgram) -> [UInt8?] {
        program.places.map { place in
            guard case let .address(address, _) = place.destination.naming else { return nil }
            return address.octets.last
        }
    }

    @Test func `a program that reached several places is one, with every connection and its whole time`() throws {
        let agent = try LedgerWords.claudeCode()
        let first = try Sampled.record(agent, LedgerWords.address(1), at: 100)
        let second = try Sampled.record(agent, LedgerWords.address(2), at: 50)
        let again = try Sampled.record(agent, LedgerWords.address(2), at: 300)
        let day = try Self.byProgram([first, second, again])
        let program = try #require(day.programs.count == 1 ? day.programs.first : nil)
        #expect(program.user.connections == 3 && program.placeCount == 2)
        #expect(program.user.firstSeen == Clock.at(50) && program.user.lastSeen == Clock.at(340))
        #expect(!program.user.isOpenNow && !program.mayHaveMorePlaces)
        #expect(day.thisMacOnly == nil && !day.mayMissPrograms)
    }

    /// The day's own order is by place, and says nothing of a program's.
    @Test func `the agents and the bots come first, then the program that reached the most places`() throws {
        let agent = try LedgerWords.claudeCode()
        let possible = try Subjects.observed("tool", kind: .possibleAgent)
        let (mail, slack, zoom) = try (Actors.app("Mail"), Actors.app("Slack"), Actors.app("Zoom"))
        let day = try Self.byProgram(
            Sampled.addresses(4, by: mail) + Sampled.addresses(3, by: possible) + Sampled.addresses(1, by: agent)
                + Sampled.addresses(2, by: zoom).map { $0.with { $0.firstSeen = 11 } }
                + Sampled.addresses(2, by: slack).map { $0.with { $0.firstSeen = 12 } }
                + [Sampled.record(Actors.app("Safari"), .ofBrowser, at: 10)]
        )
        #expect(day.programs.map(\.user.subject.kind) == [.agent, .possibleAgent, .app, .app, .app, .app])
        #expect(day.programs.map(\.placeCount) == [1, 3, 4, 2, 2, 0])
        #expect(day.programs.map(\.key).suffix(4) == [mail, zoom, slack].map(LedgerProgram.Key.init)
            + [day.programs[5].key])
        #expect(day.programs.map(\.isNeverFolded) == [true, true, false, false, false, false])
    }

    /// An app with an agent inside moves up, and nothing else of the day is another.
    @Test func `the apps with an agent inside stand after the agents and before the rest`() throws {
        let (agent, possible) = try (LedgerWords.claudeCode(), Subjects.observed("tool", kind: .possibleAgent))
        let (cursor, mail, slack) = try (Inside.registered("Cursor"), Actors.app("Mail"), Actors.app("Slack"))
        let records = try Sampled.addresses(4, by: slack) + Sampled.addresses(3, by: mail)
            + Sampled.addresses(2, by: cursor) + Sampled.addresses(1, by: possible) + Sampled.addresses(1, by: agent)
            + Sampled.ports(1, by: slack) + Sampled.ports(1, by: mail)
        let day = try Ledgers.day(of: records)
        let marked = LedgerByProgram(day, agentsInside: AgentsInside([Inside.session(agent, in: mail)]))
        #expect(marked.programs.map(\.user.subject) == [agent, possible, mail, cursor, slack])
        #expect(marked.programs.map(\.isNeverFolded) == [true, true, true, true, false])
        #expect(marked.programs.map { $0.inside?.hasOwn } == [nil, nil, false, true, nil])
        let plain = LedgerByProgram(day)
        #expect(plain.programs.map(\.user.subject) == [agent, possible, cursor, slack, mail])
        for program in plain.programs {
            let same = try #require(marked.programs.first { $0.key == program.key })
            #expect(same.user == program.user && same.places == program.places)
        }
        #expect(marked.thisMacOnly?.named.map(\.subject) == [mail, slack])
        #expect(marked.mayMissPrograms == plain.mayMissPrograms)
    }

    /// What is open now is what a reader looks for first, and the rest is by when it was last there.
    @Test func `the places open now come first, the newest first, then those last seen latest`() throws {
        let app = try Actors.app("app-a")
        func at(_ number: UInt8, _ first: Double, _ last: Double, isOpen: Bool) throws -> Record {
            try Record(app, LedgerWords.address(number)).with {
                ($0.firstSeen, $0.lastSeen, $0.end) = (first, last, isOpen ? nil : last)
            }
        }
        let records = try [
            at(1, 10, 90, isOpen: false), at(2, 20, 200, isOpen: true), at(3, 30, 95, isOpen: false),
            at(4, 40, 200, isOpen: true), at(5, 50, 90, isOpen: false),
        ]
        for records in [records, records.reversed()] {
            let day = try Self.byProgram(records, and: [Marks.watermark(200)])
            #expect(try Self.numbers(#require(day.programs.first)) == [4, 2, 3, 1, 5])
            #expect(day.programs.first?.user.isOpenNow == true)
        }
    }

    @Test func `this Mac's ports are no program's places, and one that used nothing else is there alone`() throws {
        let agent = try LedgerWords.claudeCode()
        let mail = try Actors.app("Mail")
        let day = try Self.byProgram(
            Sampled.addresses(2, by: agent) + Sampled.ports(3, by: mail).map { $0.with { $0.firstSeen = 5 } }
                + Sampled.ports(2, by: agent)
        )
        #expect(day.programs.map(\.placeCount) == [2])
        #expect(day.programs.map(\.user.connections) == [2])
        // The agent is named first, though it used fewer ports and came later.
        let local = try #require(day.thisMacOnly)
        #expect(local.named.map(\.subject) == [agent, mail])
        #expect(local.named.map(\.connections) == [2, 3] && local.leftOut == 0)
    }

    @Test func `a place that is not kept is counted and is no place`() throws {
        let (safari, tool) = try (Actors.app("Safari"), Actors.app("tool"))
        let day = try Self.byProgram([
            Sampled.record(safari, .ofBrowser), Sampled.record(safari, .ofBrowser),
            Sampled.record(tool, .notKept), Sampled.record(tool, LedgerWords.address(1)),
        ])
        #expect(day.programs.map(\.placeCount) == [1, 0])
        #expect(day.programs.map(\.ofBrowser) == [0, 2])
        #expect(day.programs.map(\.notKept) == [1, 0])
    }
}

extension LedgerByProgramTests {
    @Test func `web pages and other omissions share the same 32 users in both lists`() throws {
        let apps = try (0 ..< 33).map { try Actors.app("App-\($0)") }
            .sorted { $0.ledgerOrderBytes.lexicographicallyPrecedes($1.ledgerOrderBytes) }
        let before = try Self.byProgram(apps.map { Record($0, .notKept) })
        let selected = Set(before.programs.map(\.key))
        #expect(selected.count == 32 && before.mayMissPrograms)
        for web in [0, 32] {
            var records = apps.enumerated().map { Record($0.element, $0.offset == web ? .ofWebView : .notKept) }
            let separate = try Self.byProgram(records)
            #expect(separate.mayMissPrograms && Set(separate.programs.map(\.key)) == selected)
            // One listed app connected both ways. Its second connection cannot take another slot.
            records.append(Record(apps[1], .ofWebView).open(at: 25))
            let day = try Ledgers.day(of: records.reversed())
            let reference = try ReferenceLedger(
                start: Clock.start, scope: .wholeDay, limits: .standard, inputs: records.map { try $0.input },
                moment: Clock.start
            ).day
            #expect(day == reference)
            let turned = LedgerByProgram(day)
            #expect(turned.mayMissPrograms)
            #expect(Set(turned.programs.map(\.key)) == selected)
            #expect(day.entries.count == 2)
            #expect(day.entries.flatMap(\.users.named).count == 33)
            #expect(day.entries.reduce(0) { $0 + $1.users.leftOut } == 1)
            let mixed = try #require(turned.programs.first { $0.user.subject.id == apps[1].id })
            #expect(mixed.ofWebView == 1 && mixed.notKept == 1)
        }
    }

    /// Where a browser connects is not kept (`../decisions.md` #98), and the page does not wait for the store to clear
    /// what was seen of it before Sight knew. Its connections and its times are still said.
    @Test func `a program found to be a browser has none of the places seen before that`() throws {
        let (late, mail) = try (Actors.app("late"), Actors.app("Mail"))
        let before = try Sampled.addresses(4, by: late).map { $0.with { $0.firstSeen = 5 } }
        let mails = try Sampled.addresses(1, by: mail)
        let found = Sampled.record(late, .ofBrowser, at: 300)
        #expect(try Self.byProgram(before + mails).programs.map(\.placeCount) == [4, 1])
        for records in [before + mails + [found], [found] + mails + before] {
            let day = try Self.byProgram(records)
            #expect(day.programs.map(\.key) == [mail, late].map(LedgerProgram.Key.init))
            #expect(day.programs.map(\.placeCount) == [1, 0] && day.programs.map(\.ofBrowser) == [0, 1])
            #expect(day.programs.last?.user.connections == 5 && day.programs.last?.user.firstSeen == Clock.at(5))
        }
    }

    /// That row says where its programs were connected, and counts them.
    @Test func `a program found to be a browser is not in this Mac's row either`() throws {
        let (late, mail) = try (Actors.app("late"), Actors.app("Mail"))
        let ports = Sampled.ports(2, by: late)
        let found = Sampled.record(late, .ofBrowser, at: 300)
        #expect(try Self.byProgram(ports).thisMacOnly?.named.map(\.subject) == [late])
        let alone = try Self.byProgram(ports + [found])
        #expect(alone.thisMacOnly == nil && alone.programs.map(\.placeCount) == [0])
        let both = try Self.byProgram([found] + Sampled.ports(1, by: mail) + ports)
        #expect(both.thisMacOnly?.named.map(\.subject) == [mail])
    }

    /// Sight can treat one app of an agent as a browser and none of its other programs. Where those were connected is
    /// kept, so the one row the agent has does not say otherwise, and neither does this Mac's.
    @Test func `an agent keeps the places of its other sessions beside one treated as a browser`() throws {
        let actor = ActorID()
        let treated = try Actors.agent(actor, session: SessionID())
        let other = try Actors.agent(actor, session: SessionID())
        let records = try [Sampled.record(treated, .ofBrowsersSession)] + Sampled.addresses(2, by: other)
            + Sampled.ports(1, by: other)
        for records in [records, records.reversed()] {
            let day = try Self.byProgram(records)
            #expect(day.programs.map(\.placeCount) == [2])
            #expect(day.programs.map(\.ofBrowser) == [1] && day.programs.map(\.notKept) == [0])
            #expect(day.thisMacOnly?.named.count == 1)
        }
    }

    /// No program of another account is named (`../decisions.md` #62 a).
    @Test func `another account's connections are not here`() throws {
        let day = try Self.byProgram(Sampled.addresses(3, by: Actors.otherAccount()))
        #expect(day.programs.isEmpty && day.thisMacOnly == nil && !day.mayMissPrograms)
    }

    /// A program that outlived its session is not its agent, here as in a place's users.
    @Test func `a program left over from a session is not counted as its agent`() throws {
        let actor = ActorID()
        let running = try Actors.agent(actor, session: SessionID())
        let leftOver = try Actors.agent(actor, session: SessionID(), running: .known(false))
        let day = try Self.byProgram(Sampled.addresses(2, by: running) + Sampled.addresses(1, by: leftOver))
        #expect(day.programs.map(\.placeCount) == [2, 1])
        #expect(Set(day.programs.map(\.key)).count == 2)
    }

    // MARK: What the day does not list

    struct Limited: Sendable, CustomTestStringConvertible {
        let testDescription: String
        let limits: DestinationLedger.Limits
        var isNotKept = false
        let mayMissPrograms: Bool
        let mayHaveMorePlaces: Bool
    }

    static let limited = [
        Limited(
            testDescription: "everything is listed", limits: .standard,
            mayMissPrograms: false, mayHaveMorePlaces: false
        ),
        // One of the three users of each address and of each port is left out.
        Limited(
            testDescription: "more users than a place lists", limits: Ledgers.limits(users: 2),
            mayMissPrograms: true, mayHaveMorePlaces: true
        ),
        Limited(
            testDescription: "more places than a day lists", limits: Ledgers.limits(places: 1),
            mayMissPrograms: true, mayHaveMorePlaces: true
        ),
        // It says nothing of where anything else went.
        Limited(
            testDescription: "more of this Mac's ports than a day lists", limits: Ledgers.limits(thisMacPorts: 1),
            mayMissPrograms: true, mayHaveMorePlaces: false
        ),
        // Nor does a browser: its places are no address of any program.
        Limited(
            testDescription: "more browsers than a place lists", limits: Ledgers.limits(users: 2), isNotKept: true,
            mayMissPrograms: true, mayHaveMorePlaces: false
        ),
    ]

    @Test(arguments: limited)
    func `what the day does not list may hide a program or a place, and is said to`(_ row: Limited) throws {
        let programs = try (0 ..< 3).map { try Actors.app("app-\($0)") }
        let records = try programs.flatMap { program in
            try (row.isNotKept ? [Sampled.record(program, .ofBrowser)] : Sampled.addresses(2, by: program))
                + Sampled.ports(2, by: program)
        }
        let day = try Self.byProgram(records, limits: row.limits)
        #expect(day.mayMissPrograms == row.mayMissPrograms)
        #expect(day.programs.allSatisfy { $0.mayHaveMorePlaces == row.mayHaveMorePlaces })
        // A program not named at one port may be named at another, so none is said to be left out of the row. The two
        // browsers named are in no such row, and the third is named nowhere.
        #expect(day.thisMacOnly?.leftOut == (row.isNotKept ? nil : 0))
    }

    // MARK: Any day

    /// Over generated days: every connection of a user the day names is in one program or in this Mac's row, once, and
    /// the programs stand in their order. Every place of theirs is there, but for a browser's, on this Mac or off it.
    /// An agent is none, though Sight treats a session of its as one.
    @Test func `turning a day round loses no connection of a named user and adds none`() throws {
        var reached = [0, 0, 0, 0, 0, 0]
        for offset in 0 ..< DestinationLedgerPropertyTests.count {
            let seed = DestinationLedgerPropertyTests.firstSeed &+ UInt64(offset)
            let generated = try GeneratedDay(seed: seed)
            let day = Ledgers.day(
                generated.calls.flatMap(\.self), start: generated.start, limits: generated.limits
            )
            let turned = LedgerByProgram(day)
            let entries = day.entries.filter { $0.account == .person }
            let off = entries.filter { !$0.place.isThisMac }.flatMap(\.users.named)
            let browsers = Set(
                entries.filter { $0.place.site == .browsers }.flatMap(\.users.named)
                    .filter { $0.subject.session == nil }.map { LedgerProgram.Key($0.subject) }
            )
            let allLocal = entries.filter(\.place.isThisMac).flatMap(\.users.named)
            let local = allLocal.filter { !browsers.contains(LedgerProgram.Key($0.subject)) }
            let all = entries.filter { !$0.place.isThisMac && !$0.place.isNotKept }.flatMap(\.users.named)
            let kept = all.filter { !browsers.contains(LedgerProgram.Key($0.subject)) }
            let programs = turned.programs
            let isSame = programs.reduce(0) { $0 + $1.user.connections } == off.reduce(0) { $0 + $1.connections }
                && programs.reduce(0) { $0 + $1.placeCount } == kept.count
                && Set(programs.map(\.key)) == Set(off.map { LedgerProgram.Key($0.subject) })
                && Set(programs.map(\.key)).count == programs.count
                && programs.map(\.user.isOpenNow).contains(true) == off.contains(where: \.isOpenNow)
                && programs.map(\.user.lastSeen).max() == off.map(\.lastSeen).max()
                && (turned.thisMacOnly?.connections ?? 0) == local.reduce(0) { $0 + $1.connections }
                && zip(programs, programs.dropFirst()).allSatisfy { $0.comesBefore($1) && !$1.comesBefore($0) }
            guard isSame else {
                Issue.record("seed \(seed)")
                return
            }
            reached[0] += programs.count(where: { $0.placeCount > 1 })
            reached[1] += turned.thisMacOnly == nil ? 0 : 1
            reached[2] += turned.mayMissPrograms ? 1 : 0
            reached[3] += all.count - kept.count
            reached[4] += allLocal.count - local.count
            reached[5] += programs.count(where: { $0.ofBrowser > 0 && $0.placeCount > 0 })
        }
        if DestinationLedgerPropertyTests.count >= 100 {
            #expect(reached.allSatisfy { $0 > 0 }, "the days do not reach every part: \(reached)")
        }
    }
}

private extension LedgerUsers {
    /// The connections of the users it names.
    var connections: Int {
        named.reduce(0) { $0 + $1.connections }
    }
}
