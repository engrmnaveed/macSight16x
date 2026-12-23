// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightFlows
import SightNet

/// What the store should hold of one provider's connections, worked out from the events its reader took and nothing
/// else: the plain statement the pipeline is held to.
struct WorldLedger {
    /// How a connection that was never reported over ended.
    enum Missing: Hashable {
        /// A resync left it out: it ended inside its gap, on the stream's clock.
        case resync(ObservationGap)
        /// The stream had ended, and its next opening left it out.
        case reopened
    }

    /// One connection.
    struct Entry {
        let first: ObservedConnection
        var last: ObservedConnection
        /// When the pipeline took its first record, in seconds of the pipeline's clock.
        let taken: Double
        var missing: Missing?

        var isOpen: Bool {
            last.end == nil && missing == nil
        }

        /// Its facts as the store has them, with the far end its first record gave.
        func facts() throws -> FlowFacts {
            try Self.stored(last).with(Self.stored(first).farEnd)
        }

        private static func stored(_ record: ObservedConnection) throws -> FlowFacts {
            try FlowFacts(record, sighted: record.sighted) { $0.addingTimeInterval(CoreBench.offset) }
        }
    }

    /// A run of the stream under way: the opening, or a resync with its gap.
    private struct Run {
        var gap: ObservationGap?
        var records: [ConnectionID: ObservedConnection] = [:]
    }

    private(set) var entries: [ConnectionID: Entry] = [:]
    /// The gap of every resync, on the stream's clock.
    private(set) var gaps: [ObservationGap] = []
    /// The latest look its reader took.
    private(set) var look: Date?
    /// When the person last erased, on the stream's clock.
    private var floor: Date?
    private var run: Run?

    /// The stream was subscribed to.
    mutating func begin() {
        run = Run()
    }

    /// Everything so far is forgotten: nothing of it was stored, or Sight stopped.
    mutating func forget() {
        entries = [:]
        gaps = []
        run = nil
        look = nil
    }

    mutating func erase(at time: Double) {
        forget()
        floor = CoreBench.streamTime(time)
    }

    mutating func take(_ event: ConnectionEvent, at now: Double) {
        switch event {
        case let .appeared(record), let .updated(record), let .ended(record):
            if run != nil {
                run?.records[record.id] = record
            } else {
                take(record, now)
            }
        case let .lookedAt(time):
            look = time
        case let .gap(gap):
            // One that starts inside a run makes that run void and lengthens its gap. An opening has none.
            run = if let run {
                Run(gap: run.gap.flatMap { ObservationGap(from: $0.from, to: gap.to, reason: gap.reason) })
            } else {
                Run(gap: gap)
            }
        case .resynchronized:
            guard let run else { return }
            self.run = nil
            run.gap.map { gaps.append($0) }
            for (id, entry) in entries where entry.isOpen && run.records[id] == nil {
                entries[id]?.missing = run.gap.map { .resync($0) } ?? .reopened
            }
            run.records.values.forEach { take($0, now) }
        }
    }

    private mutating func take(_ record: ObservedConnection, _ now: Double) {
        if entries[record.id] != nil {
            entries[record.id]?.last = record
        } else if record.end == nil, floor.map({ record.firstSeen >= $0 }) ?? true {
            entries[record.id] = Entry(first: record, last: record, taken: now)
        }
    }
}
