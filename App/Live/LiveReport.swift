// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightActorsSessions
import SightCore
import SightExplain
import SightFlows
import SightNet
import SightSampling
import SightStore
import Synchronization

struct LiveReport: Sendable {
    var standing = LiveStanding.notStarted
    var failure: StoreError?
    var hold: LiveHold?
    var attempts: Int?
    var clearing: FlowClearing?
    var compaction: FlowCompaction?
    var consecutiveFailures = 0
    var recoveries = 0
    var sampler: SamplingStatus?
    var firstPassEnded = false
    var answersKnown = false
    var days: LiveDays?
}

struct LiveDays: Sendable {
    let now: StoredDays
    let activity: StoredDays
    let agents: StoredDays
    let network: StoredDays
}

extension RealParts {
    func readDays(by lists: LiveLists, over sampler: SamplingProvider) async {
        let capabilities: ProviderCapabilities = await sampler.capabilities()
        let names = DayNames(agents: lists.matcher.registry.entries, browsers: lists.made.list)
        func make() -> StoredDays {
            StoredDays(store: lists.store.flows, sources: [capabilities], names: names) {
                Calendar.autoupdatingCurrent.startOfDay(for: $0)
            }
        }
        let days = LiveDays(now: make(), activity: make(), agents: make(), network: make())
        lists.store.state.withLock {
            if !$0.stopped, lists.store.flows.hold === lists.turn {
                $0.days = days
            }
        }
    }

    func report(_ started: LiveStarted<RealParts>) async -> LiveReport {
        var report = LiveReport()
        report.sampler = await started.sampler?.status
        if let sessions = started.sessions {
            report.firstPassEnded = await sessions.service.snapshot().firstPassEnded
            report.answersKnown = await sessions.current.isKnown
        }
        if let pipeline = started.pipeline {
            report.consecutiveFailures = await pipeline.consecutiveFailures
            report.recoveries = await pipeline.recoveries
        }
        if let store = started.store {
            report.compaction = await store.flows.compaction
            report.attempts = store.flows.holdAttempts
            report.clearing = store.flows.clearing
            if store.flows.givesFarEnds {
                report.days = store.state.withLock { $0.days }
            }
        }
        return report
    }
}
