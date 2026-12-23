// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightExplain
import SightNet
import Testing

/// The Used by cell, and the names the page's rows hold: hostile ones too, in both readings.
struct DestinationUsersTests {
    static let context = LedgerWords.context

    /// The users of a place that programs with these names used, in the order given.
    static func users(_ names: [String], limits: DestinationLedger.Limits = .standard) throws -> DestinationUsers {
        let records = try names.enumerated().map { place, name in
            try Record(Actors.app(name), Places.host("files.drop.example")).with {
                $0.firstSeen = 10 + Double(place)
            }
        }
        let entry = try Ledgers.only(Ledgers.day(of: records, limits: limits))
        return DestinationRow(entry, context: context).users
    }

    @Test(arguments: [
        (["Mail"], "Mail"),
        (["Mail", "Slack"], "Mail and Slack"),
        (["Mail", "Slack", "Xcode"], "Mail, Slack, and Xcode"),
        (["Mail", "Slack", "Xcode", "Spotify"], "Mail, Slack, Xcode, and Spotify"),
        (["Mail", "Slack", "Xcode", "Spotify", "Zoom"], "Mail, Slack, and 3 more"),
    ])
    func `up to four users are named, and more are the first two and a count`(
        _ names: [String],
        _ text: String
    ) throws {
        let users = try Self.users(names)
        #expect(users.text.text == text)
        #expect(users.named.map(\.name.text) == names)
        #expect(users.named.map(\.kind) == names.map { _ in .app })
        #expect(!users.hasOthers)
    }

    /// The ledger counts the connections of the users it does not list, not how many users they were. Which ones it
    /// lists does not follow from their names, so the text is checked against those it did.
    @Test(arguments: 0 ... 3)
    func `users the ledger does not list are at least one more`(_ limit: Int) throws {
        let users = try Self.users(["Mail", "Slack", "Xcode", "Spotify"], limits: Ledgers.limits(users: limit))
        let names = users.named.map(\.name.text)
        let texts = [
            "Not known",
            "\(names.first ?? "") and at least 1 more",
            "\(names.prefix(2).joined(separator: ", ")), and at least 1 more",
            "\(names.prefix(2).joined(separator: ", ")), and at least 2 more",
        ]
        #expect(names.count == limit)
        #expect(users.text.text == texts[limit])
        #expect(users.hasOthers)
    }

    @Test func `an agent is named by its registry entry, and a program that outlived its session is not called it`(
    ) throws {
        let place = try Places.host("files.drop.example")
        let running = try LedgerWords.row([Record(LedgerWords.claudeCode(), place)]).users
        #expect(running.named.map(\.kind) == [.agent])
        #expect(running.text.reading().names.map(\.origin) == [.dataFile])
        #expect(running.text.text == "Claude Code")
        let orphan = try Actors.agent(LedgerWords.agent, session: LedgerWords.session, running: .known(false))
        let users = try LedgerWords.row([Record(orphan, place)]).users
        #expect(users.text.text != "Claude Code")
        #expect(users.text.text.contains("Claude Code"))
    }

    // MARK: Hostile names

    @Test func `a program named You is never read as the person, and a name of several words is quoted when read`(
    ) throws {
        for kind in SentenceReading.Kind.allCases {
            #expect(try Self.users(["You"]).text.reading(kind).text == "A program named You")
            #expect(try Self.users(["Mail", "You"]).text.reading(kind).text == "Mail and a program named You")
        }
        // "Mail, Slack, and 3 more" as a program's name cannot be read as three programs.
        let name = "Mail, Slack, and 3 more"
        for kind in SentenceReading.Kind.allCases {
            #expect(try Self.users([name]).text.reading(kind).text == "\u{201C}\(name)\u{201D}")
        }
    }

    @Test(arguments: ConnectionRowNameTests.names)
    func `a hostile name stays in its place in the cell, in both readings`(
        _ hostile: HostileNameSentenceTests.Hostile
    ) throws {
        let users = try Self.users(["Mail", hostile.text, "Slack"])
        let shown = Names.observed(hostile.text, reserved: AgentsWords.reserved).shown
        for sentence in [users.text] + users.named.map(\.name) {
            for kind in SentenceReading.Kind.allCases {
                let reading = sentence.reading(kind)
                #expect(Scalars.directionIsPaired(reading.text))
                #expect(!Scalars.hasControlOrBreak(reading.text))
                #expect(!reading.text.unicodeScalars.contains(where: NameMarker.isMarker))
            }
        }
        let reading = users.text.reading()
        #expect(reading.text.hasPrefix("Mail, "))
        #expect(reading.text.hasSuffix(", and Slack"))
        let covered = reading.names.map { String(reading.text[$0.range]) }
        #expect(covered == ["Mail", shown, "Slack"].compactMap(\.self))
        if hostile.text.count >= 6 {
            #expect(!String(describing: users).contains(hostile.text))
        }
    }

    /// The names a data file gives, a service's and its owner's, are never quoted, and stay in their lines.
    @Test(arguments: ConnectionRowNameTests.names)
    func `a hostile service or owner name stays in its own line`(_ hostile: HostileNameSentenceTests.Hostile) throws {
        let service = try LedgerWords.service("x", hostile.text, owner: hostile.text, category: .analytics)
        let row = try LedgerWords.row([Record(LedgerWords.claudeCode(), service)])
        let shown = Names.validated(hostile.text).shown
        for kind in SentenceReading.Kind.allCases {
            #expect(row.title.sentence.reading(kind).text == shown ?? "A service with no readable name")
            #expect(row.detail?.sentence.reading(kind).text == shown)
        }
        #expect(row.group == .analytics)
    }
}
