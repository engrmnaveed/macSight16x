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
    var hasPlace = false
    var hasStore = false
    var deleting = false
    var service: SessionService<ToldRecognizer>?
    var provider: SamplingProvider?
    var hold: LiveHold?
    var attempts: Int?
    var clearing: PastClosed?
    var compaction: FlowCompaction?
    var consecutiveFailures = 0
    var recoveries = 0
    var sampler: SamplingStatus?
    var reportedAt: Date?
    var firstPassEnded = false
    var answersKnown = false
    var days: LiveDays?

    var notice: RecordingNotice? {
        if deleting {
            return .deleting
        }
        switch clearing {
        case let .noRoom(needed):
            let formatter = SightFormatter(
                locale: .autoupdatingCurrent, calendar: .autoupdatingCurrent, timeZone: .autoupdatingCurrent
            )
            return .noRoom(needed: needed.map(formatter.byteSize))
        case .clearingFailed: return .clearingFailed
        default: break
        }
        if hold == .defaultBrowserUnknown {
            return .writeFailed
        }
        switch standing {
        case .notStarted, .starting, .opening: return .opening
        case .secondCopy: return .anotherCopy
        // Starting the flow clock can fail after the history has opened.
        case .storeNotOpen where hasStore: return .paused
        case .storeNotOpen where failure == .newerSchema: return .newer
        case .storeNotOpen where failure == .failedIntegrityCheck: return .damage
        case .storeNotOpen: return hasPlace ? .notOpened : .copyUnknown
        case .noLists: return .lists
        case .pipelineNotOpen, .over: return .paused
        case .recording where hold == .forListsSinceLong: return .heldLong
        case .recording where hold == .forLists: return .held
        case .recording where consecutiveFailures > 0: return .writeFailed
        case .recording: return days == nil ? .clearing : nil
        }
    }

    var observer: ObserverState {
        guard let sampler, let reportedAt else {
            return ObserverState(.off, since: nil, processesNotRead: .unknown(.notReported))
        }
        let activity: ObserverState.Activity = switch sampler.reading {
        case .off: .off
        case .stuck: .stuck
        case .behind: .behind
        case .notObserving: .notObserving
        case .behindCap: .behindCap
        case .starting: .starting
        case .quiet: .observing
        }
        let since = sampler.latestCompletedLook.map {
            reportedAt.addingTimeInterval($0.timeIntervalSince(sampler.moment))
        }
        return ObserverState(activity, since: since, processesNotRead: sampler.unreadableProcesses)
    }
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
        report.provider = started.sampler
        report.service = started.sessions?.service
        report.sampler = await started.sampler?.status
        report.reportedAt = clock.wallTime()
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
            report.clearing = store.flows.clearing.map { PastClosed(.clearing($0)) }
            if store.flows.givesFarEnds {
                report.days = store.state.withLock { $0.days }
            }
        }
        return report
    }
}
