// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
import SightNet
@testable import SightPresentation
@testable import SightUI
import Testing

/// The form of the page goes by what the sources of its day can know (`DayKnowledge`): a day the sampler alone saw, one
/// it saw until a network extension was there, and one that could know and has a session only looked at.
extension AgentSessionPageMakerTests {
    // MARK: With no system extension

    static let sampledLines = [
        "Claude Code | acme-api | Running for 50 min",
        "In this session Claude Code was connected to at least 16 addresses and ran at least 212 commands.",
        "Sight looks every 5 seconds, so short connections can be missed.",
        "Timeline: 09:12 to now",
        "Commands: At least 212 commands",
        "Network: At least 16 addresses",
        "Sight isn't watching files.",
        "Connected to: At least 16 addresses",
        "198.51.100.10",
        "104.16.3.35",
        "198.51.100.21",
        "198.51.100.40",
        "198.51.100.22",
        "198.51.100.23",
        "198.51.100.31",
        "This Mac / this Mac only",
        "9 more.",
        "Sight can't see lookups on this Mac, so it has no names for these addresses.",
        "Sight can't see yet how much each app sends or receives.",
    ]

    /// The first release sees connections by looking. "Not known" is nowhere, nor that the session talked: what cannot
    /// be known has no place on the page, and is said once.
    @Test func `the same session with no system extension has addresses, and says what it cannot see once`() throws {
        let page = try Day.page(Day.reading().sampled())
        #expect(Day.lines(page) == Self.sampledLines)
        #expect(try #require(Day.bars(page)).measure == .connections)
    }

    /// Demo mode's own day of looks (`--demo-sampled`), which misses the connections between two of them.
    @Test func `the day the sampler alone sees has a page of the same form`() throws {
        let notSaid = ["talked", "service", "sent", "received", "not known", "Not named", "Seen only", "group"]
        for (name, project) in [
            ("Claude Code", "acme-api"), ("Claude Code", "storefront-web"), ("Codex", nil), ("OpenClaw", nil),
        ] as [(String, String?)] {
            let page = try Day.page(Day.reading(name, in: project, seenBy: .sampler))
            let ledger = try #require(page.ledger)
            #expect(ledger.title == .connectedTo && !ledger.rows.isEmpty, "\(name)")
            #expect(ledger.columns == AgentSessionLedger.Columns(category: false, status: false, amount: false))
            #expect(try #require(Day.bars(page)).measure == .connections)
            // The state too: a look cannot tell work from idleness. But not the line that says there are no amounts.
            for line in Day.lines(page) where !line.contains("how much each app sends") {
                for word in notSaid + ["working", "idle", "active"] {
                    #expect(!line.localizedCaseInsensitiveContains(word), "\(line)")
                }
            }
        }
    }

    /// The bot ran through a night with four hours in which Sight did not. That is the reason for "at least" that
    /// matters, so it is said before the small one.
    @Test func `the page of a session through the night says when Sight was not running`() throws {
        let notRunning = "Sight wasn't running from 03:25 to 07:41, so any connections made then may not be counted."
        let page = try Day.page(Day.reading("OpenClaw", seenBy: .sampler))
        #expect(page.notice == "\(notRunning) Sight looks every 5 seconds, so short connections can be missed.")
        #expect(page.summary?.spoken.contains("was connected to at least 9 addresses") == true)
        // Told of whole but for an hour that was only looked at, it was missed in two times.
        #expect(try Day.page(Day.reading("OpenClaw")).notice
            == "Sight may have missed connections 2 times on this day.")
        #expect(try Day.page(Day.reading(seenBy: .sampler)).notice
            == "Sight looks every 5 seconds, so short connections can be missed.")
    }

    // MARK: A day that can know, and its sources

    /// The morning was only looked at and the rest is told of whole. What the day can know has its place on the page
    /// though this connection or that has none of it: the row says so itself.
    @Test func `a day looked at only until half past nine has every column, and rows without a fact say so`() throws {
        let page = try Day.page(Day.reading().sampled(until: AgentsDay.at(9, 30)))
        let ledger = try #require(page.ledger)
        #expect(ledger.title == .talkedTo && ledger.columns == SessionSamples.columns)
        // The places of the morning are addresses, in their group. They carried nothing Sight knows of, so they fold.
        let rows = ledger.rows.map { Day.row($0, ledger.columns) }
        #expect(rows.contains("Not named yet | 104.16.3.35 | Seen only | not known"))
        #expect(rows.contains("Model providers | Anthropic | In scope | received at least 3.9 MB"))
        let lines = Day.lines(page)
        // Something may have been missed in the morning, so that nothing was sent is not known.
        #expect(lines.contains("Unrecognized | files.drop.example | Stopped by you | not known"))
        #expect(lines.contains { $0.hasPrefix("In this session Claude Code talked to at least ") })
        #expect(!lines.contains { $0.contains("can't see") || $0.contains("how many connections") })
        #expect(page.notice
            == "Sight looked every 5 seconds from 00:00 to 09:30, so short connections may have been missed.")
        // Its lane is of data, and nothing is drawn where the morning's was not counted.
        let lane = try #require(Day.bars(page))
        #expect(lane.measure == .data)
        for bar in lane.bars {
            #expect((bar.amount == .notKnown) == (bar.start < AgentsDay.at(9, 30)), "\(bar.start)")
        }
    }

    /// The columns go by the sources and never by the rows. Every connection of this session was only looked at, on a
    /// day some source of which can know: each row has what is not known, in its place.
    @Test func `the page's form is the day's, whatever the session's own connections were seen by`() throws {
        let looked = try Day.reading().sampled(until: Day.now.addingTimeInterval(1))
        let page = try Day.page(looked)
        let ledger = try #require(page.ledger)
        #expect(ledger.title == .talkedTo && ledger.columns == SessionSamples.columns)
        let addresses = ledger.rows.filter { $0.content == .address }
        #expect(addresses.count == 16)
        #expect(addresses.allSatisfy { row in
            row.group.title == "Not named yet" && row.statusText == "Seen only" && row.amount == "not known"
        })
        #expect(ledger.notes.isEmpty)
        // With no connection the card has its title from the day too.
        let none = try Day.page(looked.with(inputs: looked.withoutConnections)).ledger
        #expect(none?.title == .talkedTo && none?.columns == SessionSamples.columns)
        let sampled = try Day.reading().sampled()
        let nothing = try Day.page(sampled.with(inputs: sampled.withoutConnections)).ledger
        #expect(nothing?.title == .connectedTo && nothing?.columns.category == false)
    }

    /// Each of the three facts alone, as no source of a release gives them: a part of the page made from the wrong one
    /// looks right on every other day.
    @Test func `each part of the page goes by its own fact`() throws {
        let sampled = try Day.reading().sampled()
        func page(names: Bool, amounts: Bool, decisions: Bool) throws -> AgentSessionPage {
            var coverage = ProviderCapabilities.sampling.coverage
            coverage.hostName = names ? .exact : .unavailable
            coverage.bytes = amounts ? .exact : .unavailable
            return try Day.page(sampled.with(connections: .seen(coverage, areDecided: decisions)))
        }
        let noNames = "Sight can't see lookups on this Mac, so it has no names for these addresses."
        let noAmounts = "Sight can't see yet how much each app sends or receives."

        let names = try page(names: true, amounts: false, decisions: false)
        #expect(names.ledger?.title == .connectedTo)
        #expect(names.ledger?.columns == AgentSessionLedger.Columns(category: true, status: false, amount: false))
        #expect(try #require(Day.bars(names)).measure == .connections)
        #expect(names.ledger?.notes.map(\.spoken) == [noAmounts])

        let amounts = try page(names: false, amounts: true, decisions: false)
        #expect(amounts.ledger?.title == .talkedTo)
        #expect(amounts.ledger?.columns == AgentSessionLedger.Columns(category: false, status: false, amount: true))
        #expect(try #require(Day.bars(amounts)).measure == .data)
        #expect(amounts.ledger?.notes.map(\.spoken) == [noNames])

        let decisions = try page(names: false, amounts: false, decisions: true)
        #expect(decisions.ledger?.title == .connectedTo)
        #expect(decisions.ledger?.columns == AgentSessionLedger.Columns(category: false, status: true, amount: false))
        #expect(try #require(Day.bars(decisions)).measure == .connections)
        #expect(decisions.ledger?.notes.map(\.spoken) == [noNames, noAmounts])
    }

    /// With no connection only the source says that it looks at intervals, and "Sight hasn't seen any connections."
    /// has the reason beside it. A stretch of looks says how often.
    @Test func `a session with no connection on a day of looks says that Sight only looks`() throws {
        let sampled = try Day.reading().sampled()
        let nothing = sampled.with(inputs: sampled.withoutConnections)
        let page = try Day.page(nothing)
        #expect(page.notice == "Sight looks every 5 seconds, so short connections can be missed.")
        #expect(page.ledger?.notes.map(\.spoken) == ["Sight hasn't seen any connections."])
        let bare = try Day.page(nothing.with(inputs: nothing.inputs.filter { input in
            guard case .lookedOnly = input else { return true }
            return false
        }))
        #expect(bare.notice == "Sight looks at intervals, so short connections can be missed.")
        #expect(bare.ledger?.notes.map(\.spoken) == ["Sight hasn't seen any connections."])
        // Told of every one, there was none, and nothing is to be said of it.
        let whole = try Day.reading()
        #expect(try Day.page(whole.with(inputs: whole.withoutConnections)).notice == nil)
    }

    /// More places than a ledger lists, which for this Mac's ports is 1,024: the page says how many it leaves out.
    @Test func `places past those listed are said under the rows`() throws {
        let whole = try Day.reading()
        let record = try #require(whole.inputs.lazy.compactMap { input -> ConnectionActivity? in
            guard case let .connection(record) = input, record.subject.session == whole.session.subject.session
            else { return nil }
            return record
        }.first)
        let ports = try (1 ... 1030).map { port -> BurstGrouper.Input in
            try .connection(record.going(
                to: Destination(
                    naming: .thisMac(name: nil, port: .known(port)), claim: nil, category: nil, ownerKnown: false
                ),
                as: ConnectionID()
            ))
        }
        let page = try Day.page(whole.with(inputs: ports + whole.withoutConnections))
        #expect(page.ledger?.rows.count == 1024)
        #expect(page.ledger?.notes.map(\.spoken) == ["And 6 more places, not listed here."])
        #expect(page.ledger?.caption == "At least 1,024 services, grouped by what they are")
    }

    /// The sample day lists no command of Claude Code's session in storefront-web. With no system extension Sight can
    /// have missed one, so an empty lane would say more than it knows.
    @Test func `a lane of commands is empty only where none can have been missed`() throws {
        let session = try Day.reading("Claude Code", in: "storefront-web")
        let whole = try Day.lines(Day.page(session))
        // The lane says it, and the sentence is of what the agent did.
        #expect(whole.contains("Commands: 0 commands") && !whole.contains { $0.contains(" ran ") })
        let sampled = try Day.lines(Day.page(session.sampled()))
        #expect(sampled.contains("Sight hasn't seen any commands."))
        #expect(sampled.contains("In this session Claude Code was connected to at least 5 addresses."))
        #expect(!sampled.contains { $0.contains("no total") })
        let older = try Day.lines(Day.page(Day.reading("OpenClaw").sampled()))
        #expect(older.contains("Sight hasn't seen any commands today."))
    }
}
