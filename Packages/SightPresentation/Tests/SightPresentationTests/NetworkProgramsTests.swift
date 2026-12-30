// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightDemo
@testable import SightExplain
import SightNet
@testable import SightPresentation
@testable import SightUI
import Testing

/// The card of a day whose sources have no names: by program (views.md §15.9), through the feed's own keeper.
@Suite(.hangCeiling)
@MainActor
struct NetworkProgramsTests {
    /// The sample day as the sampling provider alone would see it.
    static func sampled() throws -> DemoDayTelling {
        try DemoDayTelling(
            scenario: ActivityDemoTests.scenario, activity: ActivityDemoTests.activity(seenBy: .sampler)
        )
    }

    static func subject(_ name: String, account: Subject.Account = .person) throws -> Subject {
        try Subject(
            id: ActorID(), session: nil, kind: .program, name: .observed(ObservedString(name)),
            basis: Subject.Basis(strength: .observed, rule: nil, sessionRootRunning: nil), account: account
        )
    }

    static func address(_ last: UInt8) -> Destination {
        Destination(
            naming: .address(.ipv4(203, 0, 113, last), nameUnknown: .notCovered), claim: nil, category: nil,
            ownerKnown: false
        )
    }

    static func port(_ port: UInt16) -> Destination {
        Destination(naming: .thisMac(name: nil, port: .known(port)), claim: nil, category: nil, ownerKnown: false)
    }

    /// A connection as the sampling provider tells of it: found gone at 10:01, or open at the last look.
    static func connection(
        by subject: Subject, to destination: Destination = address(1), isOpen: Bool = false
    ) throws -> BurstGrouper.Input {
        try connection(
            by: subject, to: destination, from: NetworkDay.at(10, 0), until: isOpen ? nil : NetworkDay.at(10, 1)
        )
    }

    /// One first seen at `first` and found gone at `last`, or open at the last look where there is no `last`.
    static func connection(
        by subject: Subject, to destination: Destination, from first: Date, until last: Date?
    ) throws -> BurstGrouper.Input {
        let provider = ProviderCapabilities.sampling
        return try .connection(ConnectionActivity(
            id: ConnectionID(rawValue: UUID()), subject: subject, tool: .subjectItself, destination: destination,
            remote: .unknown(.notReported), direction: .unknown(.notReported), bytes: .unknown(.notCovered),
            firstSeen: first, firstSeenIsStart: false, lastSeen: last ?? NetworkDay.at(10, 1, 58),
            end: last.map { ConnectionEnd(time: $0, isExact: false) },
            firstContact: ConnectionActivity.FirstContact(
                forActor: .unknown(.notCovered), forMac: .unknown(.notCovered)
            ),
            verdict: nil, reason: nil, hold: nil, coverage: provider.coverage, interval: provider.interval
        ))
    }

    /// The page of these connections, whole.
    static func list(_ inputs: [BurstGrouper.Input]) async throws -> NetworkList {
        try await NetworkDay.list(NetworkDayPageTests.page(inputs, coverage: .sampled))
    }

    /// A row as a person reads it, cell by cell, in the card's order.
    static func cells(_ row: NetworkProgramRow) -> String {
        let lines = row.lines.prefix(row.linesWhenClosed)
            .map { [$0.text.spoken, $0.network].compactMap(\.self).joined(separator: " ") }
        let places = [row.title].compactMap(\.self) + lines + [row.moreWhenClosed].compactMap(\.self) + row.notes
        return "\(row.name.spoken) | \(places.joined(separator: ", ")) | \(row.lastSeen)"
    }

    static func cells(_ row: NetworkThisMacRow?) -> String? {
        row.map { "\($0.title) | \($0.users.spoken) | \($0.lastSeen)" }
    }

    /// Every word a list draws.
    static func words(_ list: NetworkList) throws -> [String] {
        let programs = try NetworkDay.programs(.list(list))
        let around = [list.headline, list.stopped, list.closing, list.fold?.words, list.fold?.showAll]
        return around.compactMap(\.self) + list.notes + list.notListed + programs.rows.map(cells)
            + [cells(programs.thisMac)].compactMap(\.self)
    }

    // MARK: Which card a day has

    /// What the sources cover decides it: the same programs, seen by a source with names, are shown by place.
    @Test func `a day of addresses alone is shown by program, and one with names by place`() async throws {
        let sampled = try await NetworkSampledDayTests.page(seenBy: .sampler)
        #expect(try !NetworkDay.programs(sampled).rows.isEmpty)
        let whole = try await NetworkSampledDayTests.page(seenBy: .everything)
        #expect(throws: NetworkFixtureFailure.self) { try NetworkDay.programs(whole) }
        #expect(try !NetworkDay.rows(whole).isEmpty)
    }

    /// Whatever a day of addresses holds it is never shown by place. Another account's places have no row, and are
    /// counted under the list, which is there with no row at all for them.
    @Test func `another account's places are counted under the list, which names none of its programs`() async throws {
        let another = try Self.subject("program-x", account: .another)
        let theirs = try [2, 3].map { try Self.connection(by: another, to: Self.address($0)) }
        let own = try Self.connection(by: Self.subject("program-y"))
        for inputs in [theirs, theirs + [own]] {
            let list = try await Self.list(inputs)
            let programs = try NetworkDay.programs(.list(list))
            #expect(programs.rows.count == inputs.count - 2 && programs.thisMac == nil)
            #expect(list.notListed == ["And at least 2 more places of another account, not listed here."])
            #expect(try !Self.words(list).joined().contains("program-x"))
        }
    }

    // MARK: The rows

    /// The agents and the bot, each agent once whatever its sessions; then the possible agent; then Cursor, the app
    /// with an agent inside, with its mark and its own line; then the rest.
    @Test func `the sampled day's rows are its programs, the agents first`() async throws {
        let page = try await NetworkSampledDayTests.page(seenBy: .sampler)
        let programs = try NetworkDay.programs(page)
        #expect(programs.rows.map(Self.cells) == [
            "Claude Code | 15 addresses, 198.51.100.10, 198.51.100.21, 13 more addresses | Now",
            "OpenClaw | 9 addresses, 198.51.100.70, 198.51.100.60, 7 more addresses | Now",
            "Codex | 4 addresses, 198.51.100.21, 192.0.2.13, 2 more addresses | 09:39",
            "aider | 198.51.100.10 | 08:38",
            "Cursor | 198.51.100.21, This may include what Cursor's own agent connected to. | 09:58",
            "Xcode | 3 addresses, 192.0.2.26, 192.0.2.25, 192.0.2.24 | 08:43",
            "Mail | 2 addresses, 198.51.100.60, 192.0.2.21 | 09:02",
            "Slack | 2 addresses, 192.0.2.20, 192.0.2.19 | 09:05",
            "Spotify | 2 addresses, 192.0.2.23, 192.0.2.22 | 09:15",
            "Safari | Not kept, Sight doesn't keep what browsers are connected to. | 09:30",
        ])
        #expect(programs.rows.map(\.actor) == [.agent, .bot, .agent] + Array(repeating: .other, count: 7))
        #expect(programs.rows.filter(\.hasAgentInside).map(\.name.spoken) == ["Cursor"])
        #expect(Self.cells(programs.thisMac) == "This Mac only | Claude Code | 09:58")
        let list = try NetworkDay.list(page)
        #expect(list.fold == nil && list.notListed.isEmpty)
    }

    /// By place, such a day had eleven rows that all read "This Mac", no address before the fold, and "30 more
    /// services." under them, below a sentence that says 26 addresses.
    @Test func `many of this Mac's ports are one row, and nothing on the page is called a service`() async throws {
        let agent = try Self.subject("program-a")
        let browser = try Self.connection(by: Self.subject("program-b"), to: .ofBrowser)
        let inputs = try (1 ... 26).map { try Self.connection(by: agent, to: Self.address($0)) }
            + (1 ... 15).map { try Self.connection(by: agent, to: Self.port(5000 + $0)) } + [browser]
        let list = try await Self.list(inputs)
        let programs = try NetworkDay.programs(.list(list))
        #expect(list.headline == "Sight saw this Mac connected to 26 different addresses today.")
        #expect(programs.rows.map(Self.cells) == [
            "program-a | 26 addresses, 203.0.113.1, 203.0.113.2, 24 more addresses | 10:01",
            "program-b | Not kept, Sight doesn't keep what browsers are connected to. | 10:01",
        ])
        #expect(Self.cells(programs.thisMac) == "This Mac only | program-a | 10:01")
        #expect(list.fold == nil && list.notListed.isEmpty)
        #expect(try !Self.words(list).contains { $0.contains("service") })
    }

    /// Where a browser connects is not kept (docs/decisions.md #98), and the page does not wait for the store to clear
    /// what was seen before Sight knew: not one of its addresses is on the page, or in a number on it.
    @Test func `a program found late to be a browser leaves no address on the page and no count of one`() async throws {
        let (late, other) = try (Self.subject("program-a"), Self.subject("program-b"))
        let seen = try (1 ... 4).map { try Self.connection(by: late, to: Self.address($0)) }
            + [Self.connection(by: late, to: Self.port(5000))]
        let others = try (4 ... 5).map { try Self.connection(by: other, to: Self.address($0)) }
        let before = try await Self.words(Self.list(seen + others))
        #expect(before.first == "Sight saw this Mac connected to 5 different addresses today.")
        #expect(before.last == "This Mac only | program-a | 10:01")
        let after = try await Self.words(Self.list(seen + others + [Self.connection(by: late, to: .ofBrowser)]))
        #expect(after.first == "Sight saw this Mac connected to 2 different addresses today.")
        #expect(after.suffix(2) == [
            "program-b | 2 addresses, 203.0.113.4, 203.0.113.5 | 10:01",
            "program-a | Not kept, Sight doesn't keep what browsers are connected to. | 10:01",
        ])
        let theirs = (1 ... 3).map { "203.0.113.\($0)" }
        #expect(!after.contains { words in theirs.contains { words.contains($0) } })
    }

    /// The addresses of the sample day are of no local network, so the words beside one are held here.
    @Test func `an address of a local network has that beside it`() async throws {
        let program = try Self.subject("program-a")
        let inputs = try [InternetAddress.ipv4(169, 254, 7, 12), .ipv4(192, 168, 1, 20), .ipv4(203, 0, 113, 1)].map {
            let naming = Destination.Naming.address($0, nameUnknown: .notCovered)
            return try Self.connection(
                by: program, to: Destination(naming: naming, claim: nil, category: nil, ownerKnown: false)
            )
        }
        let rows = try await NetworkDay.programs(.list(Self.list(inputs))).rows
        let beside = rows.flatMap(\.lines).map { [$0.text.spoken, $0.network ?? "nothing"] }
        #expect(Set(beside) == [
            ["169.254.7.12", "On a local network"], ["192.168.1.20", "On a private network"],
            ["203.0.113.1", "nothing"],
        ])
    }

    // MARK: Words, once

    @Test func `a row is worded once for as long as it says the same`() async throws {
        let network = try Self.sampled()
        let keeper = NetworkDay.keeper { network.inputs(after: $0, at: $1) }
        let first = try await LedgerKeeperTests.read(keeper)
        let rows = try NetworkDay.programs(first.page).rows
        #expect(first.worded == rows.count)
        let again = try await LedgerKeeperTests.read(keeper)
        #expect(again.worded == 0 && again.page == first.page)
    }

    /// With nothing new from the source the facts of the row are the same, and only how far the day was read is not.
    @Test func `once the day is read less far than now, no row says Now`() async throws {
        let inputs = try [Self.connection(by: Self.subject("program-x"), isOpen: true)]
        let given = LedgerInputs.onward(nil, mark: 1, inputs, coverage: .sampled).read(through: NetworkDay.now)
        let keeper = NetworkDay.keeper { position, _ in position == nil ? given : .onward(position, mark: 1, []) }
        let first = try await LedgerKeeperTests.read(keeper)
        #expect(try NetworkDay.programs(first.page).rows.map(\.lastSeen) == ["Now"])
        let later = try await LedgerKeeperTests.read(keeper, at: NetworkDay.now.addingTimeInterval(600))
        #expect(try NetworkDay.programs(later.page).rows.map(\.lastSeen) == ["10:01"] && later.worded == 1)
    }

    /// A row keeps its number, by which the view knows that it is open, whether the list is folded or not. This Mac's
    /// row shows both times and is no app: twelve and three more are the fifteen that "Show all" says and shows.
    @Test func `the list folds, opens, and gives each program one number`() async throws {
        let programs = try (0 ..< 15).map { try Self.connection(by: Self.subject("program-\($0)")) }
        let local = try Self.connection(by: Self.subject("program-15"), to: Self.port(5000))
        let given = LedgerInputs.onward(nil, mark: 1, programs + [local], coverage: .sampled)
        let keeper = NetworkDay.keeper { given.read(through: $1) }
        let folded = try await LedgerKeeperTests.read(keeper).page
        let open = try #require(await keeper.page(isOpen: true)).page
        #expect(try NetworkDay.list(folded).fold == NetworkFold(words: "3 more apps.", showAll: "Show all 15"))
        #expect(try NetworkDay.list(open).fold == nil)
        let (few, all) = try (NetworkDay.programs(folded).rows, NetworkDay.programs(open).rows)
        #expect(few.count == 12 && all.count == 15 && Array(all.prefix(12)) == few)
        #expect(Set(all.map(\.id)).count == 15)
        for page in [folded, open] {
            #expect(try Self.cells(NetworkDay.programs(page).thisMac) == "This Mac only | program-15 | 10:01")
        }
    }

    @Test func `nothing of the programs is kept when the day begins again`() async throws {
        let network = try Self.sampled()
        let keeper = NetworkDay.keeper { network.inputs(after: $0, at: $1) }
        _ = try await LedgerKeeperTests.read(keeper)
        #expect(await !keeper.keepsNothing)
        await keeper.begin(1)
        #expect(await keeper.keepsNothing)
    }
}
