// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// Which connections the Agents list says are macOS's, and what it says of those that only look like it (the lead's
/// ruling of 24 December 2026): the row "macOS" holds only what Sight read as macOS's from the process table as it
/// stands, and all the rest is one entry of the Apps row, as in Glance's line of what else is online.
struct ActorsTodayMacOSTests {
    static let context = AgentsWords.context
    static let one = "A program that looks like part of macOS"
    static let several = "Programs that look like part of macOS"

    /// macOS on some ground. A source gives every program of macOS one identifier, whatever each was read on.
    static func system(
        _ strength: AttributionStrength,
        _ id: ActorID,
        account: Subject.Account = .person
    ) throws -> Subject {
        let subject = try Subjects.system(strength: strength)
        return try Subject(
            id: id, session: nil, kind: .system, name: subject.name, basis: subject.basis, account: account
        )
    }

    /// The day of these programs, each with one connection of a second that sent 100 bytes, each to a place of its own
    /// and a second after the one before; the last `open` of them are open now.
    static func today(_ subjects: [Subject], open: Int = 0) throws -> ActorsToday {
        let inputs = try subjects.enumerated().map { number, subject in
            let place = try LedgerWords.address(UInt8(number + 1))
            return number < subjects.count - open
                ? try Flow.ended(subject, place, from: Double(number), to: Double(number) + 1)
                : try .connection(Flow.record(subject: subject, destination: place, firstSeen: Double(number)))
        }
        return ActorsToday(inputs + [Marks.watermark(20)], dayStart: Clock.start, at: Clock.at(20))
    }

    static func names(_ actors: [ActorToday]) -> [String] {
        actors.map { Sentence.appName($0, context: context).text }
    }

    /// The lines of the Apps row's title, of its totals and of macOS's row.
    static func words(_ today: ActorsToday) -> [String?] {
        [
            Sentence.appsTitle(today.appsSummary, context: context).text,
            today.appsSummary.flatMap { Sentence.appsTotals($0, context: context)?.text },
            today.macOS.flatMap { Sentence.macOSTotals($0, context: context)?.text },
        ]
    }

    // MARK: Which row

    /// So it is on every day that is only looked at: a source that looks never says that a process answers for itself.
    @Test(arguments: [AttributionStrength.incomplete, .remembered, .none])
    func `a day where nothing was read as macOS has no row of that name`(strength: AttributionStrength) throws {
        let app = try Subjects.observed("app-a")
        let system = try Self.system(strength, ActorID())
        let today = try Self.today([app, system])
        #expect(today.macOS == nil)
        #expect(Self.names(today.appsRow) == ["app-a", Self.one])
        #expect(Self.words(today) == ["Apps (2)", "0 online now · 2 addresses · sent 200 bytes", nil])
        // It alone is still a row of the page.
        let alone = try Self.today([system])
        #expect(alone.macOS == nil && Self.names(alone.appsRow) == [Self.one])
    }

    @Test func `what was read as macOS has the row, and only that is in it`() throws {
        let macOS = ActorID()
        let read = try Self.system(.observed, macOS)
        let weak = try Self.system(.incomplete, macOS)
        // One actor, whichever its latest connection was read as.
        for subjects in [[read, weak, weak], [weak, read, weak], [weak, weak, read]] {
            let today = try Self.today(subjects)
            #expect(today.actors.count == 1)
            #expect(today.macOS?.sent.exact == 100 && today.macOS?.addresses.exact == 1)
            #expect(Self.names(today.appsRow) == [Self.several])
            #expect(today.apps.first?.connections.exact == 2 && today.apps.first?.totals.sent.exact == 200)
            let words = ["Apps (at least 1)", "2 addresses · sent 200 bytes", "1 address · sent 100 bytes"]
            #expect(Self.words(today) == words)
        }
        let whole = try Self.today([read, read])
        #expect(whole.appsSummary == nil && whole.macOS?.sent.exact == 200)
    }

    /// Another account's are that account's, and never the person's macOS or the entry for what looks like it.
    @Test func `another account's stay with that account`() throws {
        let macOS = ActorID()
        let other = try Self.system(.incomplete, macOS, account: .another)
        let today = try Self.today([Self.system(.incomplete, macOS), other, Self.system(.observed, macOS)])
        #expect(today.appsRow.map(\.subject.account) == [.person, .another])
        #expect(today.appsRow.allSatisfy { $0.connections.exact == 1 })
        #expect(today.macOS?.sent.exact == 100)
    }

    /// Where two come alike, or no amount is known, the entry for what looks like macOS follows the apps.
    @Test func `the entry comes by what it sent, and after the apps it ties with`() throws {
        let macOS = ActorID()
        let system = try Self.system(.incomplete, macOS)
        let apps = try ["app-a", "app-b"].map { try Subjects.observed($0) }
        #expect(try Self.names(Self.today([system] + apps).apps) == ["app-a", "app-b", Self.one])
        #expect(try Self.names(Self.today([system, system] + apps).apps) == [Self.several, "app-a", "app-b"])
    }

    // MARK: One and several

    /// One connection is one program's. Of more, nothing says how many programs made them, since they are all one
    /// actor: the words are then those for several, and every count they are in is the least there were.
    @Test func `one connection is a program's, and more are said of programs, with a count that may be short`() throws {
        let macOS = ActorID()
        for (count, name, title) in [
            (1, Self.one, "Apps (1)"), (2, Self.several, "Apps (at least 1)"), (3, Self.several, "Apps (at least 1)"),
        ] {
            let today = try Self.today((0 ..< count).map { _ in try Self.system(.incomplete, macOS) })
            #expect(Self.names(today.appsRow) == [name])
            #expect(Self.words(today).first == title)
        }
        // Two that are told apart are several, and still one entry.
        let apart = try Self.today([Self.system(.incomplete, ActorID()), Self.system(.remembered, ActorID())])
        #expect(Self.names(apart.appsRow) == [Self.several])
        // Another account's are named by the same rule.
        let others = try Self.today((0 ..< 2).map { _ in try Self.system(.incomplete, macOS, account: .another) })
        #expect(Self.names(others.appsRow) == [Self.several])
    }

    // MARK: Glance

    /// Glance's line and the Agents list count alike, whatever was read as macOS and whatever only looks like it.
    @Test func `the line in Glance counts what the Apps row counts, and names macOS where it has a row`() throws {
        let macOS = ActorID()
        let read = try Self.system(.observed, macOS)
        let weak = try Self.system(.incomplete, macOS)
        let apps = try ["app-a", "app-b"].map { try Subjects.observed($0) }
        for (subjects, line, names) in [
            (apps + [weak], "3 apps are also online.", ["app-a", "app-b", Self.one]),
            (apps + [weak, weak], "At least 3 apps are also online.", [Self.several, "app-a", "app-b"]),
            (apps + [weak, read], "3 apps and macOS are also online.", ["app-a", "app-b", Self.one]),
            ([read, weak], "1 app and macOS are also online.", [Self.one]),
            ([weak, read], "1 app and macOS are also online.", [Self.one]),
            ([weak], "1 app is also online.", [Self.one]),
            ([read], "macOS is also online.", []),
        ] {
            let today = try Self.today(subjects, open: subjects.count)
            let online = try #require(AlsoOnlineTests.online(today))
            #expect(online.line.text == line)
            #expect(online.programs.map(\.name.text) == names)
            #expect(names == Self.names(today.appsRow))
            #expect(online.line.text.contains("macOS") == (today.macOS != nil))
            let row = today.appsSummary?.onlineNow
            #expect((row?.number ?? 0) == names.count)
            #expect((row?.exact == nil) == (line.hasPrefix("At least") || names.isEmpty))
        }
    }
}

private extension Figure<Int> {
    /// The number it holds, whole or not.
    var number: Int? {
        guard case let .known(value) = value else { return nil }
        return value
    }
}
