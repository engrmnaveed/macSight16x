// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightDemo
import SightExplain
import SightNet
@testable import SightPresentation
@testable import SightUI
import Testing

/// The page of one session (B7) as the app makes it from what a source gives (views.md §14.11): on the sample day, on
/// the same day seen with no system extension (`AgentSessionPageMakerTests+Coverage`), and wherever a part of it is not
/// known.
@Suite(.hangCeiling)
@MainActor
struct AgentSessionPageMakerTests {
    typealias Day = SessionPageDay

    static let notRead = "Sight has read connections only through 09:59, so any made since then may not be counted."

    /// What is known of an amount.
    static func number(_ amount: LedgerAmount) -> Int64 {
        switch amount {
        case let .exact(bytes), let .atLeast(bytes): Int64(clamping: bytes)
        case .notKnown: 0
        }
    }

    // MARK: The sample day

    @Test func `the page of Claude Code's session at 10-02 says what B7 does`() throws {
        #expect(try Day.lines(Day.page(Day.reading())) == [
            "Claude Code | acme-api | Working for 50 min",
            "In this session Claude Code talked to 14 services (2 new), sent 3.4 MB, received 61 MB, and ran 212 "
                + "commands.",
            "Timeline: 09:12 to now",
            "Commands: 212 commands",
            "Network: 14 services, 2 new",
            "New: a tool Claude Code ran (npx) contacted Toolchain telemetry for the first time.",
            "Stopped: Claude Code tried to send 1.2 MB to files.drop.example. You kept it stopped.",
            "Files: 1 sensitive read",
            "Read your AWS credentials file",
            "Talked to: 14 services, grouped by what they are",
            "Model providers | Anthropic | In scope | received 6.2 MB",
            "Code hosting | GitHub | In scope | received 14 MB",
            "Package registries | npm | In scope | received 38 MB",
            "Package registries | PyPI | In scope | received 2.1 MB",
            "Analytics | Toolchain telemetry | New | sent 8.0 KB",
            "This Mac | This Mac / this Mac only | In scope | received 96 KB",
            "Unrecognized | staging.acme-api.example | In scope | sent 180 KB",
            "Unrecognized | files.drop.example | Stopped by you | nothing was sent",
            "6 more, all in scope.",
        ])
    }

    /// Each session's page has the header its row has, and lanes that add up to its sentence.
    @Test func `the page of every session of the day has its row's header and its sentence's figures`() async throws {
        let list = try await AgentsDay.list(AgentsDay.page())
        let rows = list.agents + list.bots
        #expect(rows.count == 4)
        for row in rows {
            let name = try #require(AgentsDay.drawn(row.name))
            let reading = try Day.reading(name, in: AgentsDay.project(of: row))
            let page = try Day.page(reading)
            #expect(page.header.name == row.name && page.header.state == row.state)
            #expect(page.header.project == row.project)
            #expect(page.header.kind == (name == "OpenClaw" ? .bot : .agent))
            #expect(page.notReadAgain == nil && page.timeline?.endsNow == true)
            #expect(page.timeline?.span.upperBound == Day.now)
            // The sentence's sizes, to the digits it says them in.
            let bytes = reading.day(at: Day.now).bytes(of: .person)
            let lane = try #require(Day.bars(page))
            #expect(lane.measure == .data)
            let drawn = lane.bars.compactMap(\.amount.known).reduce(0, +)
            let counted = [bytes.sent, bytes.received].map(Self.number).reduce(0, +)
            #expect(drawn <= counted, "\(name)")
            #expect(name == "OpenClaw" || drawn == counted, "\(name): \(drawn) of \(counted)")
        }
    }

    /// The bot has run for 19 days: its page is of today, which began at midnight, and the night has a stretch that was
    /// only looked at and one in which Sight was not running.
    @Test func `a session that began before today has a page of today`() throws {
        let page = try Day.page(Day.reading("OpenClaw"))
        let lines = Day.lines(page)
        #expect(lines.first == "OpenClaw | Always on · 19 days")
        #expect(lines.contains { $0.hasPrefix("Today in this session OpenClaw talked to at least 9 services") })
        #expect(page.timeline?.span.lowerBound == AgentsDay.at(0, 0))
        #expect(page.timeline?.caption == "00:00 to now")
        let notKnown = try #require(Day.bars(page)).bars.filter { $0.amount == .notKnown }
        #expect(notKnown.contains { $0.start <= AgentsDay.at(5, 0) && $0.end > AgentsDay.at(5, 0) })
    }

    // MARK: What is not watched, and what did not happen

    @Test func `what is not watched is said in place of its lane, and connections have no card then`() throws {
        let reading = try Day.reading().with(
            connections: .notWatched, commands: .notWatched, files: .notWatched
        )
        let page = try Day.page(reading.with(inputs: reading.withoutConnections))
        #expect(page.ledger == nil && page.notice == nil && page.summary == nil)
        #expect(Day.lines(page) == [
            "Claude Code | acme-api | Working for 50 min",
            "Timeline: 09:12 to now",
            "Commands aren't being watched.",
            "Connections aren't being watched.",
            "Sight isn't watching files.",
        ])
    }

    /// The card is there with a line in it: with neither, a person would look for what the page left out.
    @Test func `a session with no connection says so, as surely as its source would have seen one`() throws {
        func card(_ name: String, _ reading: (AgentSessionReading) throws -> AgentSessionReading) throws -> [String] {
            let whole = try Day.reading(name)
            let page = try Day.page(reading(whole.with(inputs: whole.withoutConnections)))
            let ledger = try #require(page.ledger)
            #expect(ledger.rows.isEmpty && ledger.fold == nil && ledger.caption == nil)
            guard case let .seen(_, _, marks, total) = page.timeline?.network else { return [] }
            #expect(marks.isEmpty && total == nil)
            return ledger.notes.map(\.spoken)
        }
        #expect(try card("Claude Code") { $0 } == ["No connections yet."])
        #expect(try card("Claude Code") { try $0.sampled() } == ["Sight hasn't seen any connections."])
        // The bot's day has a time in which Sight was not running.
        #expect(try card("OpenClaw") { $0 } == ["Sight hasn't seen any connections today."])
        // Not knowing why Sight could not see hides no less.
        let (from, to) = (AgentsDay.at(9, 20), AgentsDay.at(9, 30))
        let gap = try #require(StreamGap(stream: .connections, from: from, to: to, reason: .unknown(.notReported)))
        #expect(try card("Claude Code") { $0.with(inputs: [.gap(gap)] + $0.inputs) }
            == ["Sight hasn't seen any connections."])
    }

    /// The card says why Sight treats the agent's program as a browser, and the page counts the connections.
    @Test(arguments: UnkeptPlaces.BrowserGround.allCases)
    func `the card says why no place is kept`(ground: UnkeptPlaces.BrowserGround) throws {
        let reading = try Day.reading()
        let inputs = try reading.inputs.map { input -> BurstGrouper.Input in
            guard case let .connection(record) = input, record.subject.session == reading.session.subject.session
            else { return input }
            return try .connection(record.going(to: .notKept))
        }
        let kept = reading.with(inputs: inputs, unkeptPlaces: .treatedAsBrowser(ground))
        let page = try Day.page(kept)
        let ledger = try #require(page.ledger)
        let detail = switch ground {
        case .listedSignature: "Its signature is on Sight's list of browsers."
        case .defaultBrowser: "It's part of your default browser."
        case .addedApp: "It's part of an app on your list of browsers."
        }
        #expect(ledger.rows.isEmpty && ledger.fold == nil)
        #expect(ledger.notes.map(\.spoken) == [
            "Sight treats Claude Code as a browser, so it doesn't keep what this session was connected to. Its times "
                + "are kept, and its amounts where Sight could see them.",
            detail,
        ])
        #expect(ledger.notes.last.map { String($0.drawn(.caption).characters) } == detail)
        #expect(ledger.notes.first?.nameCount == 1)
        #expect(ledger.caption?.hasSuffix(" connections") == true)
        #expect(page.summary?.spoken.contains(" had ") == true)
    }

    @Test(arguments: [UnkeptPlaces.notToldInTime, .noReasonNow])
    func `the card gives no browser reason when none is known`(why: UnkeptPlaces) throws {
        let reading = try Day.reading()
        let inputs = try reading.inputs.map { input -> BurstGrouper.Input in
            guard case let .connection(record) = input else { return input }
            return try .connection(record.going(to: .notKept))
        }
        let page = try Day.page(reading.with(inputs: inputs, unkeptPlaces: why))
        let ledger = try #require(page.ledger)
        #expect(ledger.rows.isEmpty && ledger.notes.count == 1)
        #expect(ledger.notes.first?.spoken.contains("browser") == false)
    }

    /// The store clears such a session's places by and by. Until then they are in the reading, and the page has none of
    /// them: no row, no mark that names one, and how many connections there were in place of how many services.
    @Test func `a session treated as a browser names no place, though the store still has them`() throws {
        let whole = try Day.reading()
        let reading = whole.with(unkeptPlaces: .treatedAsBrowser(.listedSignature))
        let why = "Sight treats Claude Code as a browser, so it doesn't keep what this session was connected to. Its "
            + "times are kept, and its amounts where Sight could see them."
        let count = whole.connectionCount
        #expect(count > 14)
        #expect(try Day.lines(Day.page(reading)) == [
            "Claude Code | acme-api | Working for 50 min",
            "In this session Claude Code had \(count) connections, sent 3.4 MB, received 61 MB, and ran 212 commands.",
            "Timeline: 09:12 to now",
            "Commands: 212 commands",
            "Network: \(count) connections",
            "Stopped: Claude Code tried to send 1.2 MB. You kept it stopped.",
            "Files: 1 sensitive read",
            "Read your AWS credentials file",
            "Talked to: \(count) connections",
            why,
            "Its signature is on Sight's list of browsers.",
        ])
        // Some of them gone already, it is the same page: none of the row that says Sight couldn't keep them.
        var isKept = false
        let part = try reading.with(inputs: whole.inputs.map { input in
            guard case let .connection(record) = input else { return input }
            isKept.toggle()
            return isKept ? input : try .connection(record.going(to: .notKept))
        })
        #expect(try Day.lines(Day.page(part)) == Day.lines(Day.page(reading)))
        // On a day of looks there are addresses to name.
        let looked = try Day.lines(Day.page(whole.sampled().with(unkeptPlaces: .treatedAsBrowser(.listedSignature))))
        #expect(looked.contains("Connected to: At least \(count) connections") && looked.contains(why))
        #expect(!looked.contains { $0.contains("198.51.100") || $0.contains("This Mac") || $0.contains("lookups") })
    }

    @Test func `a page has no words of its own for a session whose parts cannot be right`() throws {
        // The session begins after the moment the page is made for, so nothing of it can be so.
        let reading = try Day.reading()
        #expect(AgentSessionPageMaker(
            reading, at: AgentsDay.at(9, 0), id: AgentRow.Identity(1), identities: NetworkIdentities(),
            context: ActivityDemoTests.context
        )?.page().timeline == nil)
    }
}

// MARK: Read less far, and not read again

extension AgentSessionPageMakerTests {
    /// The connections were read through 09:59 and the processes through 10:02.
    @Test func `connections read less far than now are at least, with the line that says why`() throws {
        let reading = try Day.reading()
        let inputs = reading.inputs.filter { input in
            guard case .watermark = input else { return true }
            return false
        } + [.watermark(Watermark(
            connections: .known(AgentsDay.at(9, 59)), processes: .known(Day.now), now: Day.now
        ))]
        let page = try Day.page(reading.with(inputs: inputs))
        #expect(page.notice == Self.notRead)
        #expect(page.summary?.spoken.contains("talked to at least 14 services") == true)
        #expect(page.ledger?.caption == "At least 14 services, grouped by what they are")
        // The lane is whole where it was read, and says of no later slice that this is all, or that nothing moved.
        let bars = try #require(Day.bars(page)).bars
        let whole = try #require(Day.bars(Day.page(reading))).bars
        let unread = bars.filter { $0.end > AgentsDay.at(9, 59) }
        #expect(unread.count == 3)
        for bar in unread {
            guard case .exact = bar.amount else { continue }
            Issue.record("the slice from \(bar.start) reads whole")
        }
        #expect(bars.dropLast(3) == whole.dropLast(3) && bars.count == whole.count)
    }

    /// A page that stands as it was last read says so, and nothing on it is of now: not the caption, the axis, the
    /// state or a hold, which may have been answered since.
    @Test(arguments: [60.0, 86400])
    func `nothing on a page that was not read again says now or asks for an answer`(later: TimeInterval) throws {
        let moment = AgentsDay.at(9, 40, 20)
        let maker = try Day.maker(Day.reading(at: moment), at: moment)
        #expect(Day.lines(maker.page()).contains { $0.hasSuffix("Waiting for you.") })
        let page = maker.page(standingAt: moment.addingTimeInterval(later))
        let lines = Day.lines(page)
        let then = later < 86400 ? "09:40" : "yesterday at 09:40"
        let when = later < 86400 ? "at 09:40" : then
        #expect(lines.first == "Claude Code | acme-api | Working for 28 min, as of \(then)")
        #expect(page.notReadAgain == "Sight couldn't read this session again. This is how it was \(when).")
        #expect(page.timeline?.endsNow == false)
        #expect(page.timeline?.caption == (later < 86400 ? "09:12 to 09:40" : "Yesterday at 09:12 to 09:40"))
        for line in lines {
            #expect(!line.contains(" now") && !line.contains("Waiting"), "\(line)")
        }
        // Everything else is what was read.
        let read = maker.page()
        #expect(page.id == read.id && page.summary == read.summary && page.notice == read.notice)
        #expect(page.ledger == read.ledger && page.timeline?.span == read.timeline?.span)
        #expect(Day.bars(page)?.bars == Day.bars(read)?.bars)
        #expect(page.timeline?.commands == read.timeline?.commands && page.timeline?.files == read.timeline?.files)
    }

    // MARK: From one read to the next

    @Test func `a place keeps its row from one page to the next, and the fold names rows that are there`() throws {
        let first = try Day.maker(Day.reading(at: AgentsDay.at(9, 30)), at: AgentsDay.at(9, 30))
        let second = try Day.maker(Day.reading(), identities: first.identities)
        let before = try #require(first.page().ledger).rows
        let after = try #require(second.page().ledger)
        #expect(!before.isEmpty && after.rows.count == 14)
        for row in before {
            #expect(after.rows.first { $0.id == row.id }?.name == row.name)
        }
        #expect(Set(after.rows.map(\.id)).count == 14 && after.omitted == 0)
        let folded = try #require(after.fold).rows
        #expect(folded.count == 6 && folded.isSubset(of: Set(after.rows.map(\.id))))
    }

    /// Every row moves up when the first place leaves the day, as at midnight. Each is still the row it was, and none
    /// takes the number of the one that went, or the focus would stay on a row and find another place in it.
    @Test func `a row that moves is the same row, and none takes the number of one that went`() throws {
        let reading = try Day.reading()
        let first = try Day.maker(reading)
        let day = reading.day(at: Day.now)
        let fold = SessionFold(day, knowing: reading.knowledge(of: day), context: ActivityDemoTests.context)
        let gone = try #require(fold.all.first)
        let left = reading.with(inputs: reading.inputs.filter { input in
            guard case let .connection(record) = input else { return true }
            return LedgerPlace(record.destination, account: record.subject.account) != gone.place
        })
        let second = try Day.maker(left, identities: first.identities)
        let before = try #require(first.page().ledger).rows
        #expect(try #require(second.page().ledger).rows.map(\.id) == before.dropFirst().map(\.id))
        // Back again it is a new row.
        let third = try #require(Day.maker(reading, identities: second.identities).page().ledger).rows
        #expect(third.dropFirst().map(\.id) == before.dropFirst().map(\.id))
        #expect(third.map(\.name) == before.map(\.name) && !before.map(\.id).contains(third[0].id))
    }

    @Test func `a page made twice from one reading is one page`() throws {
        let reading = try Day.reading()
        #expect(try Day.page(reading) == Day.page(reading))
        #expect(try Day.maker(reading).page() == Day.maker(reading).page())
    }

    @Test func `an amount past what the view takes is drawn as the least it was`() {
        typealias Amount = AgentSessionTimeline.Bar.Amount
        #expect(Amount(.exact(12)) == .exact(12))
        #expect(Amount(.atLeast(12)) == .atLeast(12))
        #expect(Amount(.notKnown) == .notKnown)
        #expect(Amount(.exact(UInt64.max)) == .atLeast(.max))
        #expect(Amount(.atLeast(UInt64.max)) == .atLeast(.max))
    }

    @Test func `nothing of a page's maker is printed`() throws {
        let maker = try Day.maker(Day.reading())
        #expect(String(describing: maker) == AgentSessionPageMaker.placeholder)
        #expect(String(reflecting: maker) == AgentSessionPageMaker.placeholder)
        #expect(Mirror(reflecting: maker).children.isEmpty)
        let reading = try Day.reading()
        #expect(String(describing: reading) == AgentSessionReading.placeholder)
    }
}
