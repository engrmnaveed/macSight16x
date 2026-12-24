// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightExplain
import SightNet
import Testing

/// Which programs of a day show before "Show all" and after it, and what is said of the rest.
struct ProgramFoldTests {
    typealias Sampled = LedgerSummarySampledTests

    struct Case: Sendable, CustomTestStringConvertible {
        var agents = 0
        var apps = 0
        var shown: Int
        var footer: String?
        var showAll: String?
        var shownOpen: Int
        var footerOpen: String?

        var testDescription: String {
            "\(agents) agents and \(apps) apps"
        }
    }

    static let cases = [
        Case(agents: 1, apps: 11, shown: 12, shownOpen: 12),
        Case(agents: 1, apps: 12, shown: 12, footer: "1 more app.", showAll: "Show all 13", shownOpen: 13),
        Case(agents: 3, apps: 25, shown: 12, footer: "16 more apps.", showAll: "Show all 28", shownOpen: 28),
        // Every agent shows, whatever the number.
        Case(agents: 15, apps: 4, shown: 15, footer: "4 more apps.", showAll: "Show all 19", shownOpen: 19),
        Case(agents: 15, shown: 15, shownOpen: 15),
        Case(agents: 1, apps: 199, shown: 12, footer: "188 more apps.", showAll: "Show all 200", shownOpen: 200),
        Case(
            agents: 1, apps: 203, shown: 12, footer: "192 more apps.", showAll: "Show the first 200",
            shownOpen: 200, footerOpen: "4 more apps."
        ),
        // The list has its most rows before it is opened, so there is nothing to open.
        Case(
            agents: 202, apps: 1, shown: 200, footer: "3 more apps.", showAll: nil,
            shownOpen: 200, footerOpen: "3 more apps."
        ),
    ]

    static func day(agents: Int, apps: Int, ports: Int = 0) throws -> LedgerByProgram {
        let subjects = try (0 ..< agents).map { _ in try Actors.agent(ActorID(), session: SessionID()) }
            + (0 ..< apps).map { try Actors.app("app-\($0)") }
        // Each at an address of its own, since a place names no more than 32 programs.
        let records = try subjects.enumerated().map { place, subject in
            try Sampled.record(subject, LedgerWords.address(UInt8(place), .notCovered))
        }
        return try LedgerByProgram(Ledgers.day(
            of: records + subjects.prefix(1).flatMap { Sampled.ports(ports, by: $0) }
        ))
    }

    @Test(arguments: cases)
    func `twelve programs show, and every agent, until the list is opened`(_ row: Case) throws {
        let day = try Self.day(agents: row.agents, apps: row.apps, ports: 2)
        let closed = ProgramFold(day, context: LedgerWords.context)
        #expect(closed.shown == Array(day.programs.prefix(row.shown)))
        #expect(closed.footer?.text == row.footer && closed.showAll?.text == row.showAll)
        let open = ProgramFold(day, isOpen: true, context: LedgerWords.context)
        #expect(open.shown == Array(day.programs.prefix(row.shownOpen)))
        #expect(open.footer?.text == row.footerOpen && open.showAll == nil)
    }

    @Test func `a program that may be missing is said once, under the list`() throws {
        let program = try Actors.app("app-a")
        let records = try Sampled.addresses(3, by: program)
        #expect(try LedgerByProgram(Ledgers.day(of: records)).programsNotListed() == nil)
        let cut = try LedgerByProgram(Ledgers.day(of: records, limits: Ledgers.limits(places: 1)))
        #expect(cut.programsNotListed()?.text == "Some apps that connected may not be listed here.")
    }
}
