// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsSessions
import SightCore
import SightExplain
import SightNet
import SightPresentation
import SightSampling
import SightUI
import Synchronization

/// One run, including windows made before the record opens or left open across a change of lists.
@MainActor
final class RecordingPages {
    @MainActor private final class Delivery {
        var receive: ((LiveReport) -> Void)?
    }

    private final class Sources: Sendable {
        let activity = Mutex<DaySource?>(nil)
        let network = Mutex<DaySource?>(nil)
        let now = Mutex<DaySource?>(nil)
    }

    let owner: LiveWiring<RealParts>
    let privacy: PrivacyModels
    private let wiring: VitalsWiring
    private let board: AttentionBoard
    private let sources = Sources()
    private let recent: NowFeeds
    private(set) var report = LiveReport()
    private var reader: AgentsReader?
    private weak var installed: StoredDays?
    private var midnight: Date
    private var stopped = false
    private var waiting: CheckedContinuation<Bool, Never>?
    private lazy var context = privacy.sentences
    private weak var activity: ActivityFeed?
    private weak var network: NetworkFeed?
    private weak var agents: AgentsFeed?
    private weak var now: NowFeed?
    private weak var glance: GlanceActorsFeed?

    init(
        _ wiring: VitalsWiring, _ board: AttentionBoard, _ parts: RealParts,
        context: @escaping () -> SentenceContext = { ActivityContext.live.sentences },
        list: (LiveWiring<RealParts>) -> LiveBrowsers
    ) {
        precondition(!wiring.isDemo && parts.history === wiring.history)
        let delivery = Delivery()
        let pages = LivePages(dayHasNewData: { _ in }, status: { delivery.receive?($0) })
        owner = LiveWiring(parts: parts, pages: pages)
        self.wiring = wiring
        self.board = board
        recent = NowFeeds(wiring: wiring, board: board, agents: nil)
        midnight = Calendar.autoupdatingCurrent.startOfDay(for: wiring.now())
        let browsers = BrowserListModel(service: list(owner))
        let record = LiveRecord(owner, wiring: wiring)
        let deleting = DeleteEverythingModel(eraser: record, browsers: browsers)
        privacy = PrivacyModels(deleting: deleting, browsers: browsers, context: context)
        privacy.show = record.show
        privacy.hide = record.hide
        record.willBegin = { [weak self] in
            guard let self else { return }
            var clearing = report
            clearing.clearing = nil
            clearing.deleting = true
            clearing.standing = .opening
            clearing.days = nil
            accept(clearing)
        }
        delivery.receive = { [weak self] in self?.accept($0) }
    }

    func ready() async -> Bool {
        guard !stopped, FirstRunModel.isTrueOfLiveMode else { return false }
        guard report.notice != nil else { return true }
        return await withCheckedContinuation { waiting = $0 }
    }

    func clockChanged(woke: Bool) {
        guard !stopped else { return }
        let today = Calendar.autoupdatingCurrent.startOfDay(for: wiring.now())
        if today != midnight {
            midnight = today
            owner.beginDay()
        }
        if woke {
            Task { await owner.woke() }
        }
    }

    func stop() async {
        stopped = true
        waiting?.resume(returning: false)
        waiting = nil
        board.tellConnections(to: nil)
        activity?.stopDay()
        network?.stopDay()
        agents?.stopDay()
        now?.stopDay()
        glance?.stopDay()
        recent.stop()
        owner.beginDay()
        install(nil)
        report = LiveReport(standing: .over)
        _ = await owner.stop(.quit)
    }

    func count() async -> Observed<RunningAgents> {
        guard let service = report.service, await report.provider?.status.signingPaused == false else {
            return .unknown(.notReported)
        }
        let edition = owner.browserSessions.edition
        let snapshot = await service.snapshot()
        guard snapshot.firstPassEnded, snapshot.observedThrough != nil, snapshot.notObservedSince == nil,
              edition.isCurrent, !stopped
        else { return .unknown(.notReported) }
        let running = snapshot.sessions.filter {
            !$0.life.isEnded && $0.accountKind(personUserID: owner.parts.person) != .anotherLogin
        }
        let bots = running.count { $0.agent?.kind == .bot }
        return .known(RunningAgents(agents: running.count - bots, bots: bots))
    }

    private func accept(_ next: LiveReport) {
        guard !stopped else { return }
        // The owner already invalidates the shared day at the commit of an erase. Reopening its runs does not
        // replace the readers. A change of lists does, and the keeper must see its new source before the reset.
        let changed = next.standing != .opening && installed !== next.days?.activity
        let old = report.notice
        if report.service == nil, let service = next.service, let provider = next.provider {
            board.tellConnections { watched in
                await provider.setConnectionAttention(Attention(isWatched: watched, focus: []))
                await service.setWatched(watched)
            }
        }
        report = next
        if changed {
            install(next.days)
            midnight = Calendar.autoupdatingCurrent.startOfDay(for: wiring.now())
            owner.beginDay()
        }
        clockChanged(woke: false)
        if next.notice == nil {
            waiting?.resume(returning: true)
            waiting = nil
        }
        if old != next.notice {
            activity?.recordingChanged(next.notice)
            network?.recordingChanged(next.notice)
            agents?.recordingChanged(next.notice)
            now?.recordingChanged(next.notice)
            glance?.recordingChanged(next.notice)
        } else if !changed {
            activity?.dayHasNewData()
            network?.dayHasNewData()
            agents?.dayHasNewData()
            now?.dayHasNewData()
            glance?.dayHasNewData()
        }
    }

    private var running: RunningSessions {
        get async {
            if await report.provider?.status.signingPaused == true {
                return RunningSessions { _ in .signingPaused }
            }
            return RunningSessions(report.service, personUserID: owner.parts.person)
        }
    }

    private func install(_ days: LiveDays?) {
        installed = days?.activity
        let browsers = owner.browserSessions
        let state: @Sendable () async -> ObserverState = { [self] in await report.observer }
        sources.activity.withLock { $0 = days?.activity.source(browsers: browsers, state: state) }
        sources.network.withLock { $0 = days?.network.source(browsers: browsers, state: state) }
        sources.now.withLock { $0 = days?.now.source(browsers: browsers, state: state) }
        reader = days.map {
            AgentsReader(source: $0.agents.source(browsers: browsers, state: state), running: sessions)
        }
    }

    private var sessions: RunningSessions {
        RunningSessions { [self] in await running.now(in: $0) }
    }

    private func day(_ current: @escaping @Sendable () -> DaySource?) -> DaySource {
        DaySource(
            browsers: owner.browserSessions, coverage: DayCoverage([.sampling]), current: current,
            state: { [self] in await report.observer }
        )
    }

    private var who: AgentsSource {
        AgentsSource(
            browsers: owner.browserSessions,
            session: { [weak self] in await self?.reader?.reading(of: $0, at: $1) },
            reading: { [weak self] in await self?.reader?.reading(at: $0) }
        )
    }

    func makeGlance() -> GlanceActorsFeed {
        let feed = GlanceActorsFeed(isOfLooks: true, refresh: .whenTold, now: wiring.now) { [self] in
            GlanceActorsFeed.Source(who, context: context)
        }
        glance = feed
        feed.recordingChanged(report.notice)
        return feed
    }

    var sections: SectionFeedMakers {
        SectionFeedMakers(
            now: makeNow, activity: makeActivity, agents: makeAgents, network: makeNetwork,
            system: { [wiring, board] in wiring.makeSystemFeed(board: board, range: $0) }
        )
    }

    private func makeActivity() -> ActivityFeed {
        let feed = ActivityFeed(
            source: day { [sources] in sources.activity.withLock { $0 } }, context: context,
            refresh: .whenTold, connectivity: .vitals(wiring.provider), now: wiring.now
        )
        activity = feed
        feed.recordingChanged(report.notice)
        return feed
    }

    private func makeNetwork() -> NetworkFeed {
        let feed = NetworkFeed(
            source: day { [sources] in sources.network.withLock { $0 } }, running: sessions, context: context,
            refresh: .whenTold, connectivity: .vitals(wiring.provider), now: wiring.now
        )
        network = feed
        feed.recordingChanged(report.notice)
        return feed
    }

    private func makeAgents() -> AgentsFeed {
        let feed = AgentsFeed(
            source: who, context: context, refresh: .whenTold, connectivity: .vitals(wiring.provider), now: wiring.now
        )
        agents = feed
        feed.recordingChanged(report.notice)
        return feed
    }

    private func makeNow(_ activity: ActivityFeed) -> NowFeed {
        let since = day { [sources] in sources.now.withLock { $0 } }
        let feed = recent.makeFeed(beside: activity) { [self] in
            NowFeed.Source(who, activity: activity, sinceLook: since, context: context)
        }
        now = feed
        feed.recordingChanged(report.notice)
        return feed
    }
}
