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

    @Test func `an app with an agent inside shows whatever the number, and is counted as an app`() throws {
        let apps = try (0 ..< 20).map { try Actors.app("app-\($0)") }
        let day = try Ledgers.day(of: apps.enumerated().map { place, app in
            try Sampled.record(app, LedgerWords.address(UInt8(place), .notCovered))
        })
        let agent = try LedgerWords.claudeCode()
        let inside = AgentsInside(apps.suffix(14).map { Inside.session(agent, in: $0) })
        let fold = ProgramFold(LedgerByProgram(day, agentsInside: inside), context: LedgerWords.context)
        #expect(Set(fold.shown.map(\.user.subject.id)) == Set(apps.suffix(14).map(\.id)))
        #expect(fold.footer?.text == "6 more apps." && fold.showAll?.text == "Show all 20")
    }

    /// How many a line says there are.
    static func number(in words: Sentence) -> Int? {
        Int(words.text.filter(\.isNumber))
    }

    /// What a person adds up. The apps above the line and those it counts are all there are, before the list is opened
    /// and after, and "Show all" names that number, or the most the list can show, which it then shows. The row of this
    /// Mac stands under the apps in every one of these days, and is in none of the numbers.
    @Test(arguments: [0, 1, 11, 12, 13, 28, 199, 201])
    func `the apps that show and the ones the line counts are as many as the button says`(_ agents: Int) throws {
        for apps in [0, 1, 2, 11, 12, 13, 28, 54, 187, 188, 189, 200, 230] where 1 ... 250 ~= agents + apps {
            let all = agents + apps
            let day = try Self.day(agents: agents, apps: apps, ports: 2)
            #expect(day.thisMacOnly != nil)
            let (closed, open) = (
                ProgramFold(day, context: LedgerWords.context),
                ProgramFold(day, isOpen: true, context: LedgerWords.context)
            )
            for fold in [closed, open] {
                let more = try fold.footer.map { try #require(Self.number(in: $0)) } ?? 0
                #expect(fold.shown.count + more == all, "\(agents) agents and \(apps) apps")
            }
            #expect(open.showAll == nil && (closed.footer == nil) == (closed.shown.count == all))
            guard let button = closed.showAll else {
                #expect(closed.shown == open.shown, "with no button there is nothing more to show")
                continue
            }
            #expect(button.text == (all > 200 ? "Show the first 200" : "Show all \(all)"))
            #expect(Self.number(in: button) == open.shown.count && closed.shown.count < open.shown.count)
        }
    }

    @Test func `a program that may be missing is said once, under the list`() throws {
        let program = try Actors.app("app-a")
        let records = try Sampled.addresses(3, by: program)
        #expect(try LedgerByProgram(Ledgers.day(of: records)).programsNotListed() == nil)
        let cut = try LedgerByProgram(Ledgers.day(of: records, limits: Ledgers.limits(places: 1)))
        #expect(cut.programsNotListed()?.text == "Some apps that were online may not be listed here.")
    }
}
