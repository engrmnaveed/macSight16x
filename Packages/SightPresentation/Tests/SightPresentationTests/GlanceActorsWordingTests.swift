// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightDemo
import SightExplain
@testable import SightPresentation
import SightUI
import Testing

/// What one read of a day puts under Glance's strip (views.md §16.3): the sample day at 10:02 as A3 has it, the same
/// day only looked at, and what stands there when nothing can be listed. The words themselves are `SightExplain`'s and
/// are tested there; here, that each arrives where it belongs.
@Suite(.hangCeiling)
@MainActor
struct GlanceActorsWordingTests {
    // MARK: The sample day

    /// A3's four, but that its second is Cursor: under "Active now" an app has no row (the owner's decision of 30
    /// December 2026, M2-41), and the session that runs inside it stands there.
    @Test func `at 10-02 the sample day's agents are A3's, with Claude Code twice and Cursor in none`() async throws {
        let list = try await GlanceDay.list(GlanceDay.read(GlanceDay.reading()).actors)
        #expect(list.heading == .activeNow)
        #expect(GlanceDay.names(list) == ["Claude Code", "Claude Code", "OpenClaw", "Codex"])
        #expect(list.rows.map { AgentsDay.drawn($0.project) } == ["acme-api", "storefront-web", nil, "infra-scripts"])
        #expect(GlanceDay.lines(list) == [
            "Talking to Anthropic", "Talking to Anthropic", "Always on · 19 days", "Idle 22 min",
        ])
        #expect(list.rows.map(\.kind) == [.agent, .agent, .bot, .agent])
        #expect(AgentsDay.drawn(list.rows.first?.opens?.show) == "Show what Claude Code is talking to in acme-api")
        #expect(AgentsDay.drawn(list.rows.first?.opens?.hide) == "Hide what Claude Code is talking to in acme-api")
        // Nothing else is online at 10:02 (ruling R4: the sample day stays as it is), and nothing is behind.
        #expect(list.more == nil && list.online == nil && list.notice == nil && list.open == nil)
    }

    /// Every number is the row's own, and a row that stays keeps it in the next read.
    @Test func `the rows have a number each, which the next read keeps`() async throws {
        let agents = try AgentsDay.agents()
        let wording = GlanceActorsWording(
            source: AgentsSource(browsers: .sampleDay) { agents.reading(at: $0) }, context: ActivityDemoTests.context
        )
        let first = try #require(await wording.read(
            at: AgentsDay.now, isOffline: false, opening: nil, identities: AgentsIdentities()
        ))
        let next = try #require(await wording.read(
            at: AgentsDay.at(10, 3), isOffline: false, opening: nil, identities: first.identities
        ))
        let ids = try GlanceDay.list(first.actors).rows.map(\.id)
        #expect(Set(ids).count == 4)
        #expect(try GlanceDay.list(next.actors).rows.map(\.id) == ids)
    }

    @Test func `the row asked for has its places, and no other is read`() async throws {
        let reading = try GlanceDay.reading()
        #expect(await GlanceDay.read(reading).opened == nil)
        let rows = try await GlanceDay.list(GlanceDay.read(reading).actors).rows
        let opened = try #require(await GlanceDay.read(reading, opening: rows[0].id).opened)
        #expect(opened.row == rows[0].id)
        let places = opened.places
        #expect(GlanceDay.titles(places) == ["npm", "GitHub", "Anthropic"])
        #expect(places.rows.map(\.titleContent) == [.words, .words, .words])
        let npm = try #require(places.rows.first)
        #expect(npm.detail?.spoken == "registry.npmjs.org" && npm.detailContent == .host)
        #expect(places.rows.allSatisfy { $0.received != nil && $0.sent != nil && $0.spokenAmounts != nil })
        #expect(places.more == "11 more services in Agents")
        // Where some of the day could not be read there may have been more, as the session's page says.
        let missing = reading.with { $0.hasUnreadable = true }
        #expect(await GlanceDay.read(missing, opening: rows[0].id).opened?.places.more
            == "At least 11 more services in Agents")
        // One that no row has any more has none.
        #expect(await GlanceDay.read(reading, opening: AgentRow.Identity(99)).opened == nil)
    }

    @Test func `offline, those with nothing on this Mac wait for a connection`() async throws {
        let list = try await GlanceDay.list(GlanceDay.read(GlanceDay.reading(), isOffline: true).actors)
        #expect(GlanceDay.lines(list).prefix(2) == ["Waiting for a connection", "Waiting for a connection"])
        #expect(GlanceDay.lines(list).last == "Idle 22 min")
    }

    // MARK: A day of looks

    /// The same day as a source that only looks gives it: no name, no amount, no talk, no work and no idleness (the
    /// lead's rulings N1 and N2 on M2-14). Nothing stands under a place there, which a name could still be found for on
    /// a day with names, and "Today" stands over them, since the row above says what is open now.
    @Test func `the same day only looked at says what a look sees`() async throws {
        let reading = try GlanceDay.looked()
        let list = try await GlanceDay.list(GlanceDay.read(reading).actors)
        #expect(list.heading == .runningNow)
        #expect(list.rows.count == 4 && Set(GlanceDay.names(list)) == ["Claude Code", "Codex", "OpenClaw"])
        let row = try #require(list.rows.first { AgentsDay.drawn($0.project) == "acme-api" })
        #expect(AgentsDay.drawn(row.opens?.show) == "Show what Claude Code was connected to in acme-api")
        #expect(AgentsDay.drawn(row.line)?.hasPrefix("Connected to ") == true)
        for line in GlanceDay.lines(list) {
            let line = try #require(line)
            #expect(["Connected to ", "Running for ", "Always on"].contains { line.hasPrefix($0) }, "\(line)")
        }
        let places = try #require(await GlanceDay.read(reading, opening: row.id).opened?.places)
        #expect(places.rows.count == 3 && places.more?.hasPrefix("At least ") == true)
        #expect(GlanceDay.titles(places).allSatisfy { $0.hasPrefix("198.51.100.") } && places.period == "Today")
        for place in places.rows {
            #expect(place.titleContent == .address && place.detail == nil)
            #expect(place.received == nil && place.sent == nil && place.spokenAmounts == nil)
        }
        // On a day with names the session's own day is all of it, and nothing is said.
        let named = try GlanceDay.reading()
        let first = try #require(await GlanceDay.list(GlanceDay.read(named).actors).rows.first).id
        #expect(try #require(await GlanceDay.read(named, opening: first).opened?.places).period == nil)
    }

    /// Demo mode's own day of looks (`--demo-sampled`), which also misses what came and went between two of them.
    /// Offline too, where nobody on it waits either.
    @Test(arguments: [false, true])
    func `the day the sampler alone sees is never quiet, and nobody on it works, waits or is idle`(
        isOffline: Bool
    ) async throws {
        let agents = try DemoAgents(
            scenario: ActivityDemoTests.scenario, activity: ActivityDemoTests.activity(seenBy: .sampler)
        )
        for minute in stride(from: 0, through: 10 * 60 + 2, by: 15) {
            let moment = AgentsDay.at(minute / 60, minute % 60)
            let read = await GlanceDay.read(agents.reading(at: moment), at: moment, isOffline: isOffline)
            let status = GlanceStatus(
                read.header, connectivity: isOffline ? .notConnected : .connected, holds: nil, now: moment,
                context: ActivityDemoTests.context
            )
            #expect(status.sentence == "Vitals are live.", "\(minute)")
            let list = try GlanceDay.list(read.actors)
            #expect(list.heading == .runningNow)
            for line in GlanceDay.lines(list) {
                let line = try #require(line)
                #expect(["Connected to ", "Running for ", "Always on"].contains { line.hasPrefix($0) }, "\(line)")
            }
        }
    }

    // MARK: Nothing to list

    /// Ruling (c) on a sampled day's header: the first before anything was read, the second where the source cannot
    /// look.
    @Test func `with no connections read Glance says which it is`() async throws {
        for reading in try [GlanceDay.reading(), GlanceDay.looked()] {
            for (connections, words) in [
                (Observed<Date>.unknown(.notReported), "Connections aren't visible yet."),
                (.unknown(.notCovered), "Connections aren't being watched right now."),
            ] {
                let actors = await GlanceDay.read(GlanceDay.reading(reading, connectionsThrough: connections)).actors
                #expect(actors == .unavailable(words))
            }
        }
        let bare = AgentsDay.reading(watermark: nil)
        #expect(await GlanceDay.read(bare).actors == .unavailable("Connections aren't visible yet."))
    }

    /// "Nothing yet." is true only where every connection is told of: a look can miss one.
    @Test func `nothing was online is said only by a source that tells of everything`() async throws {
        let nothing = AgentsDay.given()
        #expect(await GlanceDay.read(nothing).actors == .empty(
            "Nothing yet. Activity appears here as soon as something on your Mac goes online."
        ))
        let looked = try GlanceDay.looked(nothing)
        #expect(await GlanceDay.read(looked).actors == .listed(GlanceActorList(heading: .runningNow, rows: [])))
    }

    /// An agent may have quit since the connections were last read, so what stands over the rows says "now" only where
    /// the line under them doesn't say that they were read less far than that (the lead's ruling).
    @Test(arguments: [false, true])
    func `the heading says "now" exactly where the line under the rows says nothing`(looked: Bool) async throws {
        let day = try looked ? GlanceDay.looked() : GlanceDay.reading()
        for (seconds, isBehind) in [(0.0, false), (-120, false), (-121, true), (-3600, true), (-86400, true)] {
            let through = Observed<Date>.known(AgentsDay.now.addingTimeInterval(seconds))
            let read = await GlanceDay.read(GlanceDay.reading(day, connectionsThrough: through))
            let list = try GlanceDay.list(read.actors)
            #expect((list.notice != nil) == isBehind, "\(seconds)")
            #expect(list.heading == (isBehind ? (looked ? .running : .active) : (looked ? .runningNow : .activeNow)))
        }
    }

    /// Where only the processes were read less far than now there is no line that says so, and a heading without its
    /// "now" would have nothing under it to say why (the same ruling).
    @Test(arguments: [false, true])
    func `the heading keeps its "now" where only the processes are behind`(looked: Bool) async throws {
        let day = try looked ? GlanceDay.looked() : GlanceDay.reading()
        let now = Observed<Date>.known(AgentsDay.now)
        for processes in [Observed.known(AgentsDay.at(9, 0)), .unknown(.notCovered)] {
            let reading = GlanceDay.reading(day, connectionsThrough: now, processesThrough: processes).reading
            #expect(!ListedDay(reading, at: AgentsDay.now).isCurrent, "the processes are behind")
            let list = try await GlanceDay.list(GlanceDay.read(reading).actors)
            #expect(list.notice == nil && !list.rows.isEmpty)
            #expect(list.heading == (looked ? .runningNow : .activeNow))
        }
    }

    /// The line under the rows says how far the connections were read, and no row says anything of now.
    @Test func `behind, the rows say how long each has run, with the line that says why`() async throws {
        for reading in try [GlanceDay.reading(), GlanceDay.looked()] {
            let behind = GlanceDay.reading(reading, connectionsThrough: .known(AgentsDay.at(9, 30)))
            let list = try await GlanceDay.list(GlanceDay.read(behind).actors)
            #expect(list.notice?.hasPrefix("Sight has read connections only through 09:30") == true)
            #expect(list.online == nil)
            for line in GlanceDay.lines(list) {
                let line = try #require(line)
                #expect(line.hasPrefix("Running for ") || line.hasPrefix("Always on"), "\(line)")
            }
        }
    }
}
