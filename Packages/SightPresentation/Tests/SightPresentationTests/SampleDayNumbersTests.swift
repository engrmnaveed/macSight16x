// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightDemo
@testable import SightExplain
import SightNet
@testable import SightPresentation
@testable import SightUI
import Testing

/// One day, one set of numbers (M2-41): how many services each session of the sample day used, Cursor and the agents
/// together, and what was sent and received, is the same on every page that says it, and it is what the day's own
/// connections add up to. So a session that a page left out, counted twice or gave another's connections shows here,
/// whichever page it is.
@Suite(.hangCeiling)
@MainActor
struct SampleDayNumbersTests {
    typealias Demo = ActivityDemoTests

    /// Who the pages have numbers for: the day's four sessions, two of them of one agent, and the app with an agent
    /// inside.
    enum Who: CaseIterable {
        case acmeAPI, storefront, codex, bot
        case cursor

        static let sessions = allCases.filter { $0 != .cursor }

        var name: String {
            switch self {
            case .acmeAPI, .storefront: "Claude Code"
            case .codex: "Codex"
            case .bot: "OpenClaw"
            case .cursor: "Cursor"
            }
        }

        var project: String? {
            switch self {
            case .acmeAPI: "acme-api"
            case .storefront: "storefront-web"
            case .codex: "infra-scripts"
            case .bot, .cursor: nil
            }
        }

        init?(_ name: String?, _ project: String?) {
            guard let who = Self.allCases.first(where: { $0.name == name && $0.project == project }) else { return nil }
            self = who
        }
    }

    /// What somebody's connections of the day add up to.
    struct Numbers {
        var connections = 0
        var services: Set<String> = []
        var sent: Int64 = 0
        var received: Int64 = 0

        static func + (one: Numbers, other: Numbers) -> Numbers {
            Numbers(
                connections: one.connections + other.connections, services: one.services.union(other.services),
                sent: one.sent + other.sent, received: one.received + other.received
            )
        }
    }

    // MARK: What the day has

    /// The connections of the day by who made them, each as it was told last.
    private static func made() throws -> [Who: Numbers] {
        let sessions = try AgentsDay.agents().reading(at: AgentsDay.now).sessions
        var latest: [ConnectionID: ConnectionActivity] = [:]
        for case let .connection(record) in try Demo.activity().inputs(through: AgentsDay.now) {
            latest[record.id] = record
        }
        var made: [Who: Numbers] = [:]
        for record in latest.values {
            guard case let .registered(entry) = record.subject.name else {
                if case .observed(ObservedString("OpenClaw")) = record.subject.name {
                    add(record, to: &made[.bot, default: Numbers()])
                }
                continue
            }
            let session = sessions.first { $0.subject.session == record.subject.session }
            var project: String?
            if record.subject.session != nil, case let .named(name, _) = session?.project {
                project = name.untrusted
            }
            let who = try #require(Who(entry.name.untrusted, project), "\(entry.name.untrusted)")
            add(record, to: &made[who, default: Numbers()])
        }
        return made
    }

    private static func add(_ record: ConnectionActivity, to numbers: inout Numbers) {
        numbers.connections += 1
        numbers.services.insert(record.destination.sentencePhrase(Demo.context))
        if case let .known(bytes) = record.bytes {
            numbers.sent += Int64(clamping: bytes.sent)
            numbers.received += Int64(clamping: bytes.received)
        }
    }

    // MARK: What each page says

    /// "At least 9 services", "14 services, 2 new", "11 more services in Agents": the number before "service".
    private static func services(in words: String?) -> Int? {
        words?.replacing(" more service", with: " service").components(separatedBy: " service").first?
            .components(separatedBy: " ").last.flatMap(Int.init)
    }

    /// The Agents page: each row's totals, and the row of the app with the mark.
    private static func agents() async throws -> [Who: String] {
        let list = try await AgentsDay.list(AgentsDay.page())
        var said: [Who: String] = [:]
        for row in list.agents + list.bots {
            let who = try #require(Who(AgentsDay.drawn(row.name), AgentsDay.project(of: row)))
            said[who] = row.totals?.spoken
        }
        for app in list.marked?.apps ?? [] {
            let who = try #require(Who(AgentsDay.drawn(app.name), nil))
            said[who] = app.detail.spoken
        }
        return said
    }

    /// Each session's own page: its sentence, and how many rows its list of places has.
    private static func sessionPages() throws -> [Who: (sentence: String, rows: Int)] {
        try Dictionary(uniqueKeysWithValues: Who.sessions.map { who in
            let page = try SessionPageDay.page(SessionPageDay.reading(who.name, in: who.project))
            return try (who, (#require(page.summary).spoken, #require(page.ledger).rows.count))
        })
    }

    /// Glance: the places under each row once it is open, and how many more there are.
    private static func glance() async throws -> [Who: Int] {
        let reading = try GlanceDay.reading()
        var said: [Who: Int] = [:]
        for row in try await GlanceDay.list(GlanceDay.read(reading).actors).rows {
            let places = try #require(await GlanceDay.read(reading, opening: row.id).opened).places
            let who = try #require(Who(AgentsDay.drawn(row.name), AgentsDay.drawn(row.project)))
            said[who] = places.rows.count + (services(in: places.more) ?? 0)
        }
        return said
    }

    /// The Now page: "14 services, 2 new" of each row.
    private static func now() async throws -> [Who: Int] {
        let stage = try NowStage(source: NowStage.source(seenBy: .everything))
        await stage.show()
        var said: [Who: Int] = [:]
        for row in try stage.day().actors.rows {
            let who = try #require(Who(AgentsDay.drawn(row.name), AgentsDay.drawn(row.project)))
            said[who] = services(in: AgentsDay.drawn(row.places))
        }
        return said
    }

    /// Activity at 4×: the rows of each, told apart by the strip's Who.
    private static func activity() async throws -> [Who: [ActivityTableRow]] {
        let feed = try ActivityEventRowFeedTests.feed()
        let rows = try await ActivityEventRowFeedTests.table(feed).rows.filter(\.isConnection)
        return Dictionary(grouping: rows) { row in
            let who = row.detail.who.spoken.components(separatedBy: " · ")
            return Who(who.first, who.count > 1 ? who[1] : nil)
        }.reduce(into: [:]) { said, entry in
            if let who = entry.key {
                said[who] = entry.value
            }
        }
    }

    /// The service of a row, or the host where the service is not recognized.
    private static func place(_ row: ActivityTableRow) -> String {
        let title = row.destination.spoken
        return title == "Not recognized" ? row.destinationDetail?.spoken ?? title : title
    }

    // MARK: - One set of numbers

    @Test func `every page says the same services of each session and of Cursor, those of the day`() async throws {
        let made = try Self.made()
        let (agents, sessions) = try await (Self.agents(), Self.sessionPages())
        let (glance, now, activity) = try await (Self.glance(), Self.now(), Self.activity())
        #expect(Set(agents.keys) == Set(Who.allCases) && Set(activity.keys) == Set(Who.allCases))
        #expect(Set(glance.keys) == Set(Who.sessions), "Cursor has no row under Active now")
        #expect(Set(now.keys) == [.acmeAPI, .storefront, .bot], "nor under Working now")
        for who in Who.allCases {
            let count = try #require(made[who]).services.count
            #expect(Self.services(in: agents[who]) == count, "Agents, \(who)")
            #expect(try Set(#require(activity[who]).map(Self.place)).count == count, "Activity, \(who)")
            if let page = sessions[who] {
                #expect(Self.services(in: page.sentence) == count && page.rows == count, "its page, \(who)")
                #expect(glance[who] == count, "Glance, \(who)")
                #expect(now[who] ?? count == count, "Now, \(who)")
            }
        }
    }

    /// What was sent and received, to the digits a page says it in. Activity says it of what has ended, and Cursor has
    /// nothing open at 10:02, so its rows add up to all of it.
    @Test func `every page says the same amounts of each session and of Cursor, those of the day`() async throws {
        let (made, size) = try (Self.made(), Demo.formatter.byteSize)
        let (agents, sessions) = try await (Self.agents(), Self.sessionPages())
        for who in Who.allCases {
            let numbers = try #require(made[who])
            #expect(try #require(agents[who]).hasSuffix(" \(size(numbers.sent))"), "Agents, \(who)")
            if let page = sessions[who] {
                #expect(page.sentence.contains(" \(size(numbers.sent))"), "sent, its page, \(who)")
                #expect(page.sentence.contains(" \(size(numbers.received))"), "received, its page, \(who)")
            }
        }
        let rows = try #require(await Self.activity()[.cursor])
        let cursor = try #require(made[.cursor])
        #expect(rows.compactMap(\.sent.bytes).reduce(0, +) == UInt64(cursor.sent))
        #expect(rows.compactMap(\.received.bytes).reduce(0, +) == UInt64(cursor.received))
        #expect(rows.allSatisfy { $0.sent.kind == .exact && $0.actor == .other && $0.verdict == .allowed })
    }

    /// Network by service names who used each, and tells no two sessions of one agent apart.
    @Test func `each agent and Cursor are in Network at the services the day has them at`() async throws {
        let made = try Self.made()
        let rows = try await NetworkDay.rows(NetworkDay.page(isOpen: true))
        func used(by who: Who...) throws -> (page: Int, day: Int) {
            let name = try #require(who.first).name
            let day = try who.reduce(into: Set<String>()) { try $0.formUnion(#require(made[$1]).services) }
            return (rows.count { $0.users.spoken.contains(name) }, day.count)
        }
        for (page, day) in try [used(by: .acmeAPI, .storefront), used(by: .codex), used(by: .bot), used(by: .cursor)] {
            #expect(page == day)
        }
        #expect(rows.filter { $0.users.spoken.contains("Cursor") }.map(\.title.spoken) == ["GitHub"])
    }

    /// The day as looks alone see it: each session's page and Network by program count the same addresses, and Claude
    /// Code's row there has those of both of its sessions.
    @Test func `on a day of looks the addresses are the same on both pages`() async throws {
        func addresses(_ who: Who) throws -> Set<String> {
            let page = try SessionPageDay.page(SessionPageDay.reading(who.name, in: who.project, seenBy: .sampler))
            // A program on this Mac is a place of the session, and no address of Network's row.
            return try Set(#require(page.ledger).rows.filter { $0.group.kind != .thisMac }.map(\.name.spoken))
        }
        let page = try await NetworkSampledDayTests.page(seenBy: .sampler)
        let rows = try NetworkDay.programs(page).rows
        func listed(_ who: Who) throws -> Set<String> {
            try Set(#require(rows.first { $0.name.spoken == who.name }).lines.map(\.text.spoken))
        }
        #expect(try listed(.acmeAPI) == addresses(.acmeAPI).union(addresses(.storefront)))
        #expect(try listed(.codex) == addresses(.codex) && listed(.bot) == addresses(.bot))
        #expect(try addresses(.storefront).count == 5 && listed(.cursor) == ["198.51.100.21"])
        let marked = rows.filter(\.hasAgentInside)
        #expect(marked.map(\.name.spoken) == ["Cursor"] && marked.map(\.actor) == [.other])
        #expect(marked.first?.notes == ["This may include what Cursor's own agent connected to."])
    }

    /// Before M2-41 the day had Cursor for an agent, as B6 and B1 do: 6 services, 1.1 MB sent and, in the guide, 18 MB
    /// received, over 52 connections. The session that took its place and what Cursor did itself add up to that.
    @Test func `the session in storefront-web and Cursor add up to what Cursor's row had`() throws {
        let made = try Self.made()
        let (session, cursor) = try (#require(made[.storefront]), #require(made[.cursor]))
        #expect(session.connections == 43 && cursor.connections == 9)
        #expect(session.services.isDisjoint(with: cursor.services))
        let both = session + cursor
        let size = Demo.formatter.byteSize
        #expect(both.connections == 52 && both.services.count == 6)
        #expect(size(both.sent) == "1.1 MB" && size(both.received) == "18 MB")
    }

    /// Every page that counts the agents counts the sessions: two at work, one idle and the bot, and never Cursor.
    @Test func `each status line counts the sessions that its page lists`() async throws {
        let list = try await AgentsDay.list(AgentsDay.page())
        #expect(list.status == "2 agents are working. 1 is idle, and 1 bot is always on.")
        #expect(list.agents.count == 3 && list.bots.count == 1)
        let stage = try NowStage(source: NowStage.source(seenBy: .everything))
        await stage.connect(.connected)
        await stage.show()
        #expect(stage.feed.page.status?.detail == "2 agents are working. Nothing new since 09:40.")
        #expect(try stage.day().actors.rows.count { $0.kind == .agent } == 2)
        let glance = try await GlanceDay.read(GlanceDay.reading())
        #expect(GlanceStatus(
            glance.header, connectivity: .connected, holds: nil, now: AgentsDay.now, context: Demo.context
        ).detail == "2 agents working.")
        #expect(try GlanceDay.list(glance.actors).rows.count == 4)
    }
}
