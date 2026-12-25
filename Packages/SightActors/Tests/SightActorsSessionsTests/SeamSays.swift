// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore

/// Everything a seam says that a page or the provider can ask of it, but how often it changed: what one that forgot
/// everything and one started at that moment must agree on.
struct SeamSays: Equatable {
    var sessions: [AgentSession]
    var latest: Date?
    var observedThrough: Date?
    var notObservedSince: Date?
    var firstPassEnded: Bool
    var counts: SessionCounts
    var attention: Attention
    /// The answer and the records along the line of each process asked about.
    var answers: [ProcessKey: SessionAttribution]
    var records: [ProcessKey: [ObservedProcess]]

    init(_ seam: SessionSeam<some SessionAgentRecognizer>, of processes: some Sequence<ProcessKey>) {
        self.init(seam.snapshot(), attention: seam.attention)
        for process in processes {
            answers[process] = seam.attribution(of: process)
            records[process] = seam.records(along: process)
        }
    }

    /// What it says with no process asked about.
    init(_ snapshot: SessionSnapshot, attention: Attention) {
        sessions = snapshot.sessions
        latest = snapshot.latest
        observedThrough = snapshot.observedThrough
        notObservedSince = snapshot.notObservedSince
        firstPassEnded = snapshot.firstPassEnded
        counts = snapshot.counts
        self.attention = attention
        answers = [:]
        records = [:]
    }

    /// Whether it says nothing at all: no session, moment, count or gap, not that the first pass is over, nothing to
    /// watch for, and of every process asked about that it has not been seen.
    var isNothing: Bool {
        sessions.isEmpty && latest == nil && observedThrough == nil && notObservedSince == nil && !firstPassEnded
            && counts == SessionCounts() && attention.focus.isEmpty
            && answers.values.allSatisfy { $0 == .notYetSeen } && records.values.allSatisfy(\.isEmpty)
    }
}

extension Sequence<ProcessEvent> {
    /// The opening a provider gives a new subscriber once it has told these events: every process that runs, as it
    /// stands, in the order they were first told of, and the marker.
    func openingAfter() -> [ProcessEvent] {
        var order: [ProcessKey] = []
        var running: [ProcessKey: ObservedProcess] = [:]
        for event in self {
            switch event {
            case let .appeared(record), let .changed(record):
                if running.updateValue(record, forKey: record.key) == nil {
                    order.append(record.key)
                }
            case let .exited(record):
                running[record.key] = nil
                order.removeAll { $0 == record.key }
            case .gap, .resynchronized, .firstPassEnded:
                break
            }
        }
        return order.compactMap { running[$0] }.map(ProcessEvent.appeared) + [.resynchronized]
    }

    /// Every process these events tell of.
    var processes: Set<ProcessKey> {
        Set(compactMap { event in
            switch event {
            case let .appeared(record), let .changed(record), let .exited(record): record.key
            case .gap, .resynchronized, .firstPassEnded: nil
            }
        })
    }
}
