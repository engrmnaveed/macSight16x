// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightDemo
@testable import SightExplain
@testable import SightPresentation
import SightUI
import Testing

/// Demo mode's sample day as the Agents feed shows it (B6), read as the app reads it: with the bundled registry and
/// public suffix list, in the copy guide's 24-hour format. Its figures are the guide's "Actors today" (§8), and the
/// same ones Activity's bursts give.
@Suite(.hangCeiling)
@MainActor
struct AgentsDemoTests {
    /// A row as a person reads it, cell by cell.
    struct Row: Equatable {
        var name: String?
        var state: String?
        var project: String?
        var totals: String?
        var sent: String?
        var exposure: String?

        init(_ row: AgentRow) {
            name = AgentsDay.drawn(row.name)
            state = AgentsDay.drawn(row.state)
            project = AgentsDay.drawn(row.project)
            totals = AgentsDay.drawn(row.totals)
            sent = AgentsDay.drawn(row.sent)
            exposure = AgentsDay.drawn(row.exposure)
        }

        init(
            _ name: String, _ state: String, project: String? = nil, totals: String? = nil, sent: String? = nil,
            exposure: String? = nil
        ) {
            self.name = name
            self.state = state
            self.project = project
            self.totals = totals
            self.sent = sent
            self.exposure = exposure
        }
    }

    // MARK: - B6 at 10:02

    /// B6 but for OpenClaw's "Today: at least": three of its connections, at 03:10, were only sampled, with no count of
    /// what they carried, so its figures are lower bounds, and are never said as if they were the whole; and they are
    /// today's, of a session that has run for 19 days (views.md §14.5). And B6 has Cursor as its second agent, where
    /// the day has Claude Code's session inside Cursor (M2-41, screen-spec B6).
    @Test func `at 10:02 the list is the frame's`() async throws {
        let list = try await AgentsDay.list(AgentsDay.page())
        #expect(list.status == "2 agents are working. 1 is idle, and 1 bot is always on.")
        #expect(list.agents.map(Row.init) == [
            Row(
                "Claude Code", "Working for 50 min", project: "acme-api",
                totals: "14 services, 2 new · sent 3.4 MB", sent: "sent 3.4 MB"
            ),
            Row(
                "Claude Code", "Working for 1 h 15 min", project: "storefront-web · Inside Cursor",
                totals: "5 services · sent 810 KB", sent: "sent 810 KB"
            ),
            Row(
                "Codex", "Idle 22 min · active 1 h 35 min today", project: "infra-scripts",
                totals: "4 services · sent 210 KB", sent: "sent 210 KB"
            ),
        ])
        #expect(list.possibleAgents.map(Row.init) == [
            Row("aider", "Talks to a model provider and runs other tools."),
        ])
        #expect(list.bots.map(Row.init) == [
            Row(
                "OpenClaw", "Always on · 19 days",
                totals: "Today: at least 9 services · sent at least 640 KB", sent: "sent at least 640 KB today",
                exposure: "Reachable from your network"
            ),
        ])
        #expect(list.footnote == nil && list.notice == nil && list.rest == nil && !list.isOffline)
        #expect((list.agents + list.possibleAgents + list.bots).allSatisfy { $0.scope == nil && $0.trend == nil })
    }

    /// The owner's decision of 30 December 2026 (M2-41): Cursor is an app with an agent inside. It has a group of its
    /// own between the agents and the other apps, says why it has the mark, and is no agent's row.
    @Test func `the app with an agent inside, Cursor, has a group of its own`() async throws {
        let list = try await AgentsDay.list(AgentsDay.page())
        #expect(list.marked?.apps.map(AgentInsidePagesTests.words) == [[
            "Cursor", "Claude Code is running in it. Cursor's own agent can't be told apart from the app.",
            "At least 1 service · sent at least 300 KB",
        ]])
        let rows = list.agents + list.possibleAgents + list.bots
        #expect(!rows.contains { AgentsDay.drawn($0.name) == "Cursor" })
        #expect(!list.others.flatMap(\.entries).contains { AgentsDay.drawn($0.name) == "Cursor" })
        #expect(list.others.first?.title.hasPrefix("Other apps (") == true)
    }

    /// The Apps row of the guide's table, and each app in it. A browser has its connections and no service, and the
    /// line over the apps says why (the owner's ruling of 16 December 2026). They are of the whole day, and Sight was
    /// not running from 03:25 to 07:41, so all but how many are online now are said with "at least" (the lead's ruling
    /// on the feed's review).
    @Test func `the Apps row opens to each app, the browser by its connections alone`() async throws {
        let list = try await AgentsDay.list(AgentsDay.page())
        #expect(list.others.map(\.kind) == [.apps, .system])
        let apps = try #require(list.others.first)
        #expect(apps.title == "Other apps (at least 6)" && apps.entries.count == 6)
        #expect(apps.summary == "0 online now · at least 9 services and at least 1 address · sent at least 5.2 MB")
        #expect(apps.note == "Sight doesn't keep what the apps on your list of browsers are connected to.")
        #expect(apps.entries.map { [AgentsDay.drawn($0.name), AgentsDay.drawn($0.detail)] } == [
            ["Safari", "At least 8 connections · sent at least 2.0 MB"],
            ["Slack", "At least 2 services · sent at least 1.5 MB"],
            ["Mail", "At least 2 services · sent at least 1.0 MB"],
            ["Xcode", "At least 3 services · sent at least 500 KB"],
            ["Spotify", "At least 2 services · sent at least 200 KB"],
            ["sync-helper", "Another account on this Mac · at least 1 connection · sent at least 12 KB"],
        ])
        let system = try #require(list.others.last)
        #expect(system.title == "macOS" && !system.isExpandable)
        #expect(system.summary == "At least 12 services · sent at least 1.4 MB")
    }

    /// `../decisions.md` #62 a: another account's program is listed as another account's, by its connections alone. The
    /// Apps row counts it, since it lists it, and no word of it is an agent's.
    @Test func `another account's program is no agent nor a possible one, and the Apps row counts it`() async throws {
        let list = try await AgentsDay.list(AgentsDay.page())
        let rows = list.agents + list.possibleAgents + list.bots
        #expect(!rows.contains { AgentsDay.drawn($0.name) == "sync-helper" })
        let inputs = try AgentsDay.connections { $0.account == .another }
        #expect(!inputs.isEmpty)
        let alone = try await AgentsDay.list(AgentsDay.page(AgentsDay.reading(inputs: inputs)))
        #expect(alone.status == "No agents found.")
        let apps = try #require(alone.others.first)
        #expect(apps.title == "Apps (1)" && apps.note == nil && apps.entries.count == 1)
        #expect(apps.summary == "0 online now · 1 address · sent 12 KB")
    }

    /// A name is drawn in its own style and quoted only where it is heard (§12.3).
    @Test func `each name has its place, and a project is quoted for VoiceOver`() async throws {
        let list = try await AgentsDay.list(AgentsDay.page())
        let claude = try #require(list.agents.first)
        #expect(claude.name.nameCount == 1 && claude.project?.nameCount == 1)
        #expect(claude.state?.nameCount == 0 && claude.totals?.nameCount == 0)
        #expect(claude.project?.spoken == "“acme-api”")
        #expect(list.others.flatMap(\.entries).allSatisfy { $0.name.nameCount == 1 && $0.detail.nameCount == 0 })
    }

    // MARK: - The guide, and Activity

    /// The guide's "Actors today": services, new ones and what was sent, exact for a session that began after the
    /// day's gap, and with "at least" for the rows that are of the whole day.
    @Test func `every total is the guide's`() async throws {
        let list = try await AgentsDay.list(AgentsDay.page())
        let table = try CopyGuide.table(after: "**Actors today:**")
        // "14 services, 2 new · sent 3.4 MB", from the guide's cells for an actor, or for its session in a project.
        func totals(_ name: String, in project: String? = nil, atLeast: String = "") throws -> String {
            let cells = try #require(table.first { cells in
                cells.first?.hasPrefix(name) == true && (project == nil || project == cells[3])
            }, "no \(name)")
            let new = ["0", "—"].contains(cells[6]) ? "" : ", \(cells[6]) new"
            let services = cells[5] == "1" ? "service" : "services"
            return "\(atLeast)\(cells[5]) \(services)\(new) · sent \(atLeast)\(cells[7])"
        }
        for agent in list.agents {
            let name = try #require(AgentsDay.drawn(agent.name))
            #expect(try AgentsDay.drawn(agent.totals) == totals(name, in: AgentsDay.project(of: agent)))
        }
        let cursor = try #require(list.marked?.apps.first).detail.spoken
        #expect(try cursor.lowercased() == totals("Cursor", atLeast: "at least ").lowercased())
        // The guide counts no other account's program. The row lists one, whose one place has no name.
        let apps = try totals("Safari", atLeast: "at least ")
            .replacingOccurrences(of: " services", with: " services and at least 1 address")
        #expect(list.others.first?.summary == "0 online now · " + apps)
        #expect(try list.others.last?.summary.lowercased() == totals("macOS", atLeast: "at least ").lowercased())
    }

    /// The same inputs, grouped as Activity groups them and added up here, give the numbers the list says
    /// (`ActorsTodayPropertyTests` holds the rule over generated streams). Activity says what a burst carried only once
    /// all of it has ended, and the list counts what an open connection has sent so far, so what was sent is compared
    /// where every burst of the row has ended.
    @Test func `the list and Activity give the same numbers for the same inputs`() async throws {
        let formatter = ActivityDemoTests.formatter
        var whole = 0
        for moment in [AgentsDay.at(8, 30), AgentsDay.at(9, 20), AgentsDay.now] {
            let activity = try ActivityDemoTests.activity()
            let bursts = BurstGrouper.group(activity.inputs(through: moment)).filter { $0.connections > 0 }
            let list = try await AgentsDay.list(AgentsDay.page(at: moment))
            for row in list.agents {
                let name = try #require(AgentsDay.drawn(row.name))
                let session = try AgentsDay.session(named: name, in: AgentsDay.project(of: row)).subject.session
                let own = bursts.filter { $0.subject.session == session }
                // Every place of the day's sessions has a name, so each is a service (`Destination.Naming.counted`).
                #expect(own.allSatisfy { $0.destination.naming.counted == .service })
                let places = Set(own.map { BurstKey.Destination($0.destination.naming) }).count
                let new = Set(own.filter { $0.firstContact.forActor == .known(true) }
                    .map { BurstKey.Destination($0.destination.naming) }).count
                let sent = own.map { burst -> Int64? in
                    if case let .known(bytes) = burst.bytes {
                        Int64(bytes.sent)
                    } else {
                        nil
                    }
                }
                let services = "\(places) service\(places == 1 ? "" : "s")" + (new == 0 ? "" : ", \(new) new")
                let totals = try #require(AgentsDay.drawn(row.totals))
                let place: Comment = "\(name) at \(formatter.clockTime(moment))"
                if sent.contains(nil) {
                    #expect(totals.hasPrefix("\(services) · sent "), place)
                } else {
                    let sum = sent.compactMap(\.self).reduce(0, +)
                    #expect(totals == "\(services) · sent \(formatter.byteSize(sum))", place)
                    whole += 1
                }
            }
        }
        #expect(whole >= 4, "too few rows have only ended bursts to compare what was sent")
    }

    // MARK: - Other moments of the day

    /// The lead's ruling Q17: a row is a session going on. Before one began it has no row.
    @Test func `the day's rows come as its sessions begin`() async throws {
        func names(_ moment: Date) async throws -> [String?] {
            let list = try await AgentsDay.list(AgentsDay.page(at: moment))
            return (list.agents + list.possibleAgents + list.bots).map { AgentsDay.drawn($0.name) }
        }
        #expect(try await names(AgentsDay.at(3, 0)) == ["OpenClaw"])
        #expect(try await names(AgentsDay.at(8, 30)) == ["Codex", "OpenClaw"])
        #expect(try await names(AgentsDay.at(8, 40)) == ["Codex", "aider", "OpenClaw"])
    }

    /// At 03:00 the bot is all there is, and the list says that it is whole (F3, Very little).
    @Test func `a list of one row says that others appear when they run`() async throws {
        let list = try await AgentsDay.list(AgentsDay.page(at: AgentsDay.at(3, 0)))
        #expect(list.status == "1 bot is always on.")
        #expect(list.footnote == "Bots and other agents appear here when they run.")
    }
}
