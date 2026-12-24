// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightExplain
@testable import SightPresentation
@testable import SightUI
import Testing

/// The form of the page goes by what the sources of its day can know (`DayKnowledge`): a day the sampler alone saw, one
/// it saw until a network extension was there, and one that could know and has a session only looked at.
extension AgentSessionPageMakerTests {
    // MARK: With no system extension

    static let sampledLines = [
        "Claude Code | acme-api | Working for 50 min",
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
        for name in ["Claude Code", "Cursor", "Codex", "OpenClaw"] {
            let page = try Day.page(Day.reading(name, seenBy: .sampler))
            let ledger = try #require(page.ledger)
            #expect(ledger.title == .connectedTo && !ledger.rows.isEmpty, "\(name)")
            #expect(ledger.columns == AgentSessionLedger.Columns(category: false, status: false, amount: false))
            #expect(try #require(Day.bars(page)).measure == .connections)
            // But the state, which is the list's own word for the session, and the line that says there are no amounts.
            for line in Day.lines(page).dropFirst() where !line.contains("how much each app sends") {
                for word in notSaid {
                    #expect(!line.localizedCaseInsensitiveContains(word), "\(line)")
                }
            }
        }
    }

    // MARK: A day that can know, and its sources

    /// The bot ran through a night with four hours in which Sight did not. That is the reason for "at least" that
    /// matters, so it is said before the small one.
    @Test func `the page of a session through the night says when Sight was not running`() throws {
        let notRunning = "Sight wasn't running from 03:25 to 07:41, so any connections made then may not be counted."
        let page = try Day.page(Day.reading("OpenClaw", seenBy: .sampler))
        #expect(page.notice == "\(notRunning) Sight looks every 5 seconds, so short connections can be missed.")
        #expect(page.summary?.spoken.contains("was connected to at least 9 addresses") == true)
        // Told of whole but for an hour that was only looked at, it was missed in two times.
        #expect(try Day.page(Day.reading("OpenClaw")).notice == "Sight may have missed connections at 2 times today.")
        #expect(try Day.page(Day.reading(seenBy: .sampler)).notice
            == "Sight looks every 5 seconds, so short connections can be missed.")
    }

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

    /// The sample day lists no command of Cursor's. With no system extension Sight can have missed one, so an empty
    /// lane would say more than it knows.
    @Test func `a lane of commands is empty only where none can have been missed`() throws {
        let whole = try Day.lines(Day.page(Day.reading("Cursor")))
        // The lane says it, and the sentence is of what the agent did.
        #expect(whole.contains("Commands: 0 commands") && !whole.contains { $0.contains(" ran ") })
        let sampled = try Day.lines(Day.page(Day.reading("Cursor").sampled()))
        #expect(sampled.contains("Sight hasn't seen any commands."))
        #expect(sampled.contains("In this session Cursor was connected to at least 6 addresses."))
        #expect(!sampled.contains { $0.contains("no total") })
        let older = try Day.lines(Day.page(Day.reading("OpenClaw").sampled()))
        #expect(older.contains("Sight hasn't seen any commands today."))
    }
}
