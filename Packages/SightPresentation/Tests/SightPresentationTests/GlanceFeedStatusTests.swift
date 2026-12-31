// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightDemo
import SightExplain
@testable import SightPresentation
import SightUI
import SightVitals
import Testing

/// Glance's feed with its agents (views.md §16.3): when it tells them that the strip shows, and that the header and
/// the rows are of one read. Demo mode's whole Glance at 10:02 is here too, as the app wires it.
@Suite(.hangCeiling)
@MainActor
struct GlanceFeedStatusTests {
    static let live = GlanceStatus(sentence: "Vitals are live.", detail: nil)
    static let quiet = GlanceStatus(sentence: "All quiet.", detail: "2 agents working.")

    /// Glance over a scripted provider whose network is connected, with these agents.
    static func glance(
        _ agents: GlanceActorsFeed,
        _ provider: ScriptedProvider = ScriptedProvider(table: GlanceTable.laptop)
    ) async -> GlanceFeed {
        await GlanceFeedTests.calmMinute(provider)
        let clock = TestNow(GlanceFeedTests.openedAt)
        let presenter = MeterPresenter(display: CountingDisplay(), isDemo: false, increasedContrast: false)
        return GlanceFeed(
            provider: provider,
            now: clock.closure,
            meter: { presenter.picture },
            board: AttentionBoard(provider: provider, processes: nil, now: clock.closure),
            agents: agents,
            processes: nil,
            holdProcesses: { _ in },
            refreshInterval: .seconds(3600)
        )
    }

    /// The sample day's agents behind a gate, so that a test acts before they are read.
    static func gated() throws -> (feed: GlanceActorsFeed, gate: Gate) {
        let agents = try AgentsDay.agents()
        let gate = Gate()
        let feed = GlanceActorsFeedTests.feed { moment in
            await gate.pass()
            return agents.reading(at: moment)
        }
        return (feed, gate)
    }

    // MARK: Opening

    /// Glance opens on the vitals and does not wait for the agents: they load under the strip.
    @Test func `the strip shows before the agents are read, and the header follows their read at once`() async throws {
        let (agents, gate) = try Self.gated()
        let glance = await Self.glance(agents)
        #expect(agents.started == 0)
        await glance.open()
        #expect(glance.model?.status == Self.live && agents.actors == .loading(.activeNow))
        await gate.waitForArrivals(1)
        let before = try #require(glance.model)
        await gate.letOneThrough()
        await agents.settle()
        let after = try #require(glance.model)
        #expect(after.status == Self.quiet)
        #expect(after.tiles == before.tiles && after.now == before.now && after.meter == before.meter)
        glance.close()
        #expect(glance.model == nil && agents.actors == .loading(.activeNow))
    }

    /// The first read waits for the call that the day was brought (`GlanceActorsOpeningTests`), and Glance waits for
    /// neither. The call may come while it still reads its vitals, so the wait begins before them.
    @Test(arguments: [true, false])
    func `the first read is of what was brought, also where that came before the strip`(isEarly: Bool) async throws {
        let (agents, provider) = try (AgentsDay.agents(), ScriptedProvider(table: GlanceTable.laptop))
        let feed = GlanceActorsFeedTests.feed(refresh: .whenTold) { agents.reading(at: $0) }
        let glance = await Self.glance(feed, provider)
        await provider.hold()
        async let opened: Void = glance.open()
        await provider.waitUntilHeld()
        if isEarly {
            feed.dayHasNewData()
            #expect(feed.started == 0, "nothing is read before the strip shows")
        }
        await provider.release()
        await opened
        #expect(glance.model?.status == Self.live && feed.started == (isEarly ? 1 : 0))
        if !isEarly {
            feed.dayHasNewData()
        }
        await feed.settle()
        #expect(glance.model?.status == Self.quiet && feed.started == 1)
        glance.close()
    }

    /// A closed Glance is told nothing: a read that was out changes no model.
    @Test func `closed while the agents are read, it stays closed`() async throws {
        let (agents, gate) = try Self.gated()
        let glance = await Self.glance(agents)
        await glance.open()
        await gate.waitForArrivals(1)
        glance.close()
        await gate.letOneThrough()
        await agents.settle()
        #expect(glance.model == nil && agents.published == 0)
    }

    // MARK: A dropdown in the strip's place

    @Test func `behind a dropdown the agents read nothing, and are there when the strip is back`() async throws {
        let agents = try AgentsDay.agents()
        let feed = GlanceActorsFeedTests.feed { agents.reading(at: $0) }
        let glance = await Self.glance(feed)
        await glance.open()
        await feed.settle()
        let shown = feed.actors
        await glance.show(.cpu)
        #expect(glance.model == nil && feed.actors == shown)
        glance.holdPromptStands(true)
        #expect(glance.model == nil, "a dropdown has no status to word again")
        glance.holdPromptStands(false)
        await glance.back()
        #expect(glance.model?.status == Self.quiet && feed.actors == shown && feed.started == 1)
        glance.close()
    }

    // MARK: The hold prompt

    /// Ruling R3 (b) on M2-14: in the turn the prompt's window comes, and until it goes, whatever is read meanwhile.
    @Test func `while the hold prompt stands the header says that one thing needs the person`() async throws {
        let held = GlanceStatus(sentence: "One thing needs you now.", detail: nil)
        let (agents, gate) = try Self.gated()
        let glance = await Self.glance(agents)
        glance.holdPromptStands(true)
        await glance.open()
        #expect(glance.model?.status == held)
        await gate.waitForArrivals(1)
        await gate.letOneThrough()
        await agents.settle()
        #expect(glance.model?.status == held)
        glance.holdPromptStands(false)
        #expect(glance.model?.status == Self.quiet)
        glance.holdPromptStands(true)
        #expect(glance.model?.status == held)
        glance.close()
    }

    /// Until the first read is in, the header draws blocks where its sentence goes (F1). A prompt beside it ends that
    /// for as long as it stands. Whatever draws the header is told, as it comes and as it goes.
    @Test func `while the agents load the header has its sentence only while the hold prompt stands`() async throws {
        let (agents, gate) = try Self.gated()
        let glance = await Self.glance(agents)
        await glance.open()
        await gate.waitForArrivals(1)
        #expect(agents.actors == .loading(.activeNow) && !agents.isStatusKnown)
        for stands in [true, false] {
            let told = CallCount()
            withObservationTracking {
                _ = agents.isStatusKnown
            } onChange: {
                told.add()
            }
            glance.holdPromptStands(stands)
            #expect(agents.isStatusKnown == stands && told.value == 1)
        }
        await gate.letOneThrough()
        await agents.settle()
        #expect(agents.isStatusKnown)
        glance.close()
        #expect(!agents.isStatusKnown, "the next opening loads again")
    }

    // MARK: Live mode and demo mode

    /// Ruling R3 (a) on M2-14. Live mode reads no connections yet, so its header has nothing to call quiet and nobody
    /// to count, connected or offline.
    @Test(arguments: [NetworkConnectivity.connected, .notConnected])
    func `live mode's header never says that all is quiet`(_ connectivity: NetworkConnectivity) async {
        let provider = ScriptedProvider(table: GlanceTable.laptop)
        await provider.record(MetricSample(source: MeterSources.network, time: GlanceFeedTests.openedAt, readings: [
            MetricID(NetworkMetrics.connectivity): .known(Double(connectivity.rawValue)),
        ]))
        let clock = TestNow(GlanceFeedTests.openedAt)
        let glance = GlanceFeed(
            provider: provider,
            now: clock.closure,
            meter: { nil },
            board: AttentionBoard(provider: provider, processes: nil, now: clock.closure),
            agents: .unavailable(),
            processes: nil,
            holdProcesses: { _ in },
            refreshInterval: .seconds(3600)
        )
        await glance.open()
        await glance.agents.settle()
        #expect(glance.model?.status == GlanceStatus(
            sentence: "Vitals are live.", detail: connectivity == .notConnected ? "This Mac is offline." : nil
        ))
        #expect(glance.agents.actors == .unavailable("Connections aren't visible yet."))
        glance.close()
    }

    /// Demo mode at 10:02, through the app's own wiring: A3's strip, header and rows.
    @Test func `in demo mode Glance at 10-02 is A3's`() async throws {
        let wiring = VitalsWiringTests.demoWiring(VitalsWiringTests.session(), factory: CallCount(), store: CallCount())
        let board = AttentionBoard(provider: wiring.provider, processes: wiring.processes, now: wiring.now)
        let agents = try AgentsDay.agents()
        let feed = GlanceActorsFeed(
            isOfLooks: false, refresh: .everyMinute, now: wiring.now,
            waitForLimit: { await AgentsDay.untilCancelled() },
            source: {
                GlanceActorsFeed.Source(
                    AgentsSource(browsers: .sampleDay) { agents.reading(at: $0) },
                    context: ActivityDemoTests.context
                )
            }
        )
        let glance = wiring.makeGlanceFeed(board: board, meter: { nil }, agents: feed)
        await glance.open()
        await feed.settle()
        let model = try #require(glance.model)
        #expect(GlanceTileText.shown(model) == ["23%", "61%", "4.2 MB/s", "310 KB/s", "78%"])
        #expect(model.status == Self.quiet)
        #expect(try GlanceDay.names(GlanceDay.list(feed.actors))
            == ["Claude Code", "Claude Code", "OpenClaw", "Codex"])
        glance.close()
    }
}
