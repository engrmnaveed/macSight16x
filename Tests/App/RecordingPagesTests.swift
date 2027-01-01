// SPDX-License-Identifier: Apache-2.0

import AppKit
import SightActorsCore
import SightActorsSessions
import SightCore
import SightExplain
@testable import SightPresentation
import SightSampling
import SightStore
@testable import SightUI
import SightVitals
import Synchronization
import Testing

/// All the feeds of an open window, including the ones behind the section in sight. No AppKit window is made.
@MainActor
@Suite(.timeLimit(.minutes(5)))
struct RecordingPagesTests {
    @MainActor final class Run {
        let rig: RecordingRig
        let wiring: VitalsWiring
        let pages: RecordingPages
        let board: AttentionBoard
        let activity: ActivityFeed
        let agents: AgentsFeed
        let network: NetworkFeed
        let glance: GlanceActorsFeed
        let now: NowFeed
        let display = ItemInNoBar()
        let meter: MeterFeed<ItemInNoBar>
        let presenter: MeterPresenter<ItemInNoBar>

        var owner: LiveWiring<RealParts> {
            pages.owner
        }

        init(_ rig: RecordingRig, bundle: ActivityContext = .live, change: (inout RealParts) -> Void = { _ in }) {
            self.rig = rig
            let wiring = VitalsWiring(
                demo: nil, makeLiveSources: { [] }, makeLiveProcesses: { nil },
                liveNow: { rig.time.wallTime().addingTimeInterval(rig.time.pageOffset.withLock { $0 }) }
            )
            self.wiring = wiring
            board = AttentionBoard(provider: wiring.provider, processes: nil, now: wiring.now)
            var parts = rig.parts(provider: wiring.provider, history: wiring.history)
            change(&parts)
            let pages = RecordingPages(wiring, board, parts, context: { bundle.sentences }, list: { owner in
                LiveBrowsers(owner, choose: { URL(filePath: "/Applications/Reader.app") }, read: { _ in
                    let app = RecordingApps.app()
                    return InstalledApp(place: app.place, name: app.name, program: app.program, signing: .ofNobody)
                })
            })
            self.pages = pages
            let sections = pages.sections
            activity = sections.activity()
            network = sections.network()
            agents = sections.agents()
            now = sections.now(activity)
            glance = pages.makeGlance()
            presenter = MeterPresenter(
                display: display, isDemo: false, readsConnections: true, increasedContrast: false
            )
            meter = wiring.makeMeterFeed(board: board, presenter: presenter)
            meter.countAgents { await pages.count() }
            wiring.start()
        }

        func start() async throws {
            let task = Task { await self.owner.start() }
            try await rig.wait {
                let state = await self.owner.standing
                return state == .opening || state == .recording
            }
            try await rig.advance { self.pages.report.standing == .recording }
            await task.value
            try await rig.wait { await self.owner.firstMinuteEnded }
            try await rig.wait { self.pages.report.days != nil }
            let service = try #require(pages.report.service)
            try await rig.wait {
                if case .answered = await service.attribution(of: self.rig.reads.key) {
                    return true
                }
                return false
            }
        }

        func show() async {
            activity.setShown(true)
            network.setShown(true)
            agents.setShown(true)
            now.setShown(true)
            glance.open()
            glance.show(nil)
            await owner.glanceOpens()
            await meter.present()
        }

        func settle() async throws {
            try await rig.wait { self.now.vitalsBuilt > 0 }
            var waited = Set<Task<Void, Never>>()
            while true {
                await activity.settle()
                await agents.settle()
                let pending = [network.reading, now.reads.reading, glance.reads.reading].compactMap(\.self)
                    .filter { waited.insert($0).inserted }
                guard !pending.isEmpty else { return }
                for task in pending {
                    await task.value
                }
            }
        }

        func stop() async {
            meter.stop()
            await pages.stop()
            _ = await wiring.stop(within: .seconds(2))
        }

        func showing(_ notice: RecordingNotice) -> Bool {
            guard case let .unavailable(line) = activity.page,
                  case let .unavailable(detail) = network.page,
                  case let .unavailable(list) = agents.page,
                  case let .unavailable(header) = glance.actors,
                  case let .unavailable(content) = now.page.content else { return false }
            return line == notice.line && header == line && content == line
                && detail.title == notice.title && detail.detail == notice.detail
                && list.title == notice.title && list.detail == notice.detail
        }

        var agentCounts: [Int] {
            var counts: [Int] = []
            if case let .list(list) = agents.page {
                counts.append(list.agents.count)
            }
            if case let .listed(list) = glance.actors {
                counts.append(list.rows.count)
            }
            if case let .listed(day) = now.page.content {
                counts.append(day.actors.rows.count)
            }
            return counts
        }

        var lines: [String] {
            guard case let .timeline(timeline) = activity.page else { return [] }
            return timeline.lines.map(\.spoken)
        }

        var places: [String] {
            guard case let .list(list) = network.page else { return [] }
            switch list.card {
            case let .byPlace(ledger): return ledger.rows.map(\.title.spoken)
            case let .byProgram(programs): return programs.rows.flatMap(\.lines).map(\.text.spoken)
            }
        }
    }
}

extension RecordingPagesTests {
    /// Use the shipped rules without copying any of the identifiers into fixtures.
    private func addPrograms(_ rig: RecordingRig) throws {
        let registry = try AgentRegistry(decoding: rig.registry)
        let catalog = try BrowserCatalog(decoding: rig.catalog)
        let known = try #require(catalog.entries.compactMap { $0.programs.first }.first { $0.team != nil })
        func extra(_ pid: Int32, team: ObservedString?, identifier: ObservedString) -> RecordingReads.Extra {
            RecordingReads.Extra(
                key: ProcessKey(pid: pid, startMicroseconds: 10),
                path: ObservedString("/Applications/Test-\(pid).app/Contents/MacOS/Test-\(pid)"),
                identity: SigningIdentity(
                    signingIdentifier: identifier, teamIdentifier: team,
                    isPlatformBinary: false, isAdHoc: false, validity: .anchoredToApple
                )
            )
        }
        var programs: [RecordingReads.Extra] = []
        for entry in registry.entries where entry.isSessionRoot {
            guard case let .codeSignature(team, identifier) = entry.rules.first else { continue }
            programs.append(extra(Int32(101 + programs.count), team: team, identifier: identifier))
            if programs.count == 2 {
                break
            }
        }
        try #require(programs.count == 2)
        programs.append(extra(103, team: known.team, identifier: known.signingIdentifier))
        rig.reads.others.withLock { $0 = programs }
    }

    @Test func `two running agents, a browser and a late classification reach the same day`() async throws {
        let rig = try RecordingRig()
        try addPrograms(rig)
        let run = Run(rig)
        try await run.start()
        let days = try #require(run.pages.report.days)
        let all = [days.activity, days.now, days.network, days.agents]
        #expect(Set(all.map(ObjectIdentifier.init)).count == 4)
        #expect(run.activity.browsers === run.owner.browserSessions)
        try await rig.record(1, by: run.owner, count: 4)
        try await rig.advance {
            await run.owner.glanceOpens()
            return try rig.count("SELECT count(*) FROM session") >= 2
        }
        // The two rows can commit before the engine settles its first pass. Only then may the meter count them.
        let service = try #require(run.pages.report.service)
        try await rig.advance { await service.snapshot().firstPassEnded }
        for source in all {
            #expect(await source.retainedBytes == 0)
        }
        #expect(try rig.count("SELECT count(*) FROM flow WHERE remote_address = x'CB007167'") == 0)
        #expect(try rig.places().flows == 3)
        await run.show()
        try await run.settle()
        #expect(run.now.wording?.source.sinceLook.stored === days.now)
        #expect(!run.lines.isEmpty && !run.places.isEmpty)
        #expect(run.agentCounts == [2, 2, 2])
        try #require(await run.pages.count() == .known(RunningAgents(agents: 2, bots: 0)))
        try await rig.wait { run.presenter.picture?.rows.last == 2 }
        #expect(!run.places.contains { $0.contains("203.0.113.103") })
        #expect(!run.lines.contains { $0.contains("203.0.113.103") })
        try await learnBrowser(in: run)
        rig.reads.signingPaused.withLock { $0 = true }
        try #require(run.pages.report.sampler?.signingPaused == false)
        #expect(await !run.pages.count().isKnown)
        run.agents.dayHasNewData()
        await run.agents.settle()
        let warning = "Sight can't tell right now which agents are running."
        switch run.agents.page {
        case let .list(list): #expect(list.status == warning)
        case let .unavailable(reason): #expect(reason.title == warning)
        default: Issue.record("Missing signing pause")
        }
        await run.stop()
        #expect(run.agentCounts.isEmpty && run.places.isEmpty && run.lines.isEmpty)
    }

    private func learnBrowser(in run: Run) async throws {
        let rig = run.rig
        guard case let .list(list) = run.agents.page else { throw Missing.page }
        let hidden = ["203.0.113.101", "203.0.113.102"]
        try #require(hidden.allSatisfy { place in run.places.contains { $0.contains(place) } })
        let row = try #require(list.agents.first)
        let session = try #require(run.agents.session(of: row.id))
        let set = run.owner.browserSessions
        let before = set.edition
        run.now.setShown(false)
        try await rig.record(2, by: run.owner, count: 5)
        let shown = run.now.vitalsBuilt
        run.now.setShown(true)
        #expect(set.include([session], of: before.day))
        #expect(!before.isCurrent && set.ids.contains(session))
        #expect(run.agentCounts.isEmpty && run.places.isEmpty && run.lines.isEmpty)
        try await rig.wait { run.now.vitalsBuilt > shown }
        try await run.settle()
        #expect(run.agentCounts == [2, 2, 2])
        let left = hidden.filter { place in run.places.contains { $0.contains(place) } }
        #expect(left.count == 1)
        for place in hidden where !left.contains(place) {
            #expect(!run.lines.contains { $0.contains(place) })
        }
        #expect(!set.include([SessionID(rawValue: UUID())], of: before.day))
    }

    enum Missing: Error {
        case page
    }

    @Test func `a press while the writer is held clears every page and later connections appear`() async throws {
        let rig = try RecordingRig()
        let run = Run(rig)
        try await run.start()
        try await rig.record(1, by: run.owner, count: 1)
        await run.show()
        try await run.settle()
        try #require(!run.lines.isEmpty && !run.places.isEmpty && run.glance.isStatusKnown)
        let models = run.pages.privacy
        await models.refresh()
        let actions = PrivacyAndDataActions(deleting: models.deleting, browsers: models.browsers)
        let before = run.owner.browserSessions.edition
        run.now.setShown(false)
        try await rig.whileWriterIsBusy {
            actions.deleting.ask()
            try #require(models.deleting.settingsQuestion != nil)
            actions.deleting.confirm()
            try await rig.wait { await run.owner.deletion != nil }
            #expect(models.deleting.stage == .deleting)
            #expect(await run.owner.standing == .opening)
            #expect(run.pages.report.standing != .recording)
            #expect(run.pages.report.notice == .deleting)
            #expect(run.activity.page == .unavailable(RecordingNotice.deleting.line))
            let places = try rig.places()
            #expect(places.flows == 1)
        }
        await models.deleting.task?.value
        #expect(models.deleting.failure == nil && models.deleting.stage == .idle)
        #expect(!before.isCurrent && run.owner.browserSessions.ids.isEmpty)
        #expect(try rig.places() == .none)
        #expect(try rig.count("SELECT count(*) FROM flow") == 0)
        #expect(run.lines.isEmpty && run.places.isEmpty && run.agentCounts.allSatisfy { $0 == 0 })
        #expect(run.now.lastLook.moment == nil)
        try await rig.advance { run.pages.report.standing == .recording }
        try await rig.record(2, by: run.owner, count: 1)
        await run.owner.tellPages()
        try await run.settle()
        #expect(!run.lines.isEmpty)
        #expect(try rig.count("SELECT count(*) FROM flow WHERE remote_address = x'CB007101'") == 0)
        #expect(run.places.contains { $0.contains("203.0.113.2") })
        await run.stop()
    }
}
