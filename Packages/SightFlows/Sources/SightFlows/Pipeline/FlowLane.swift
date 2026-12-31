// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightNet

/// What an opening or a resync has restated so far, to be applied as a whole at its marker.
struct FlowRestated: Sendable {
    /// The gap before a resync, on the stream's clock; `nil` for an opening.
    var gap: ObservationGap?

    /// The latest record of each connection, in the order they came.
    private(set) var records: [ObservedConnection] = []

    /// The latest look it restated, on the stream's clock.
    var looked: Date?

    private var places: [ConnectionID: Int] = [:]

    /// Takes in a record, in place of an earlier one of the same connection. Says whether there was room for it: the
    /// contract holds a run to as many records as a stream may have open.
    mutating func take(_ record: ObservedConnection) -> Bool {
        if let place = places[record.id] {
            records[place] = record
            return true
        }
        guard records.count < ProviderStream.openRecordLimit else { return false }
        places[record.id] = records.count
        records.append(record)
        return true
    }

    /// Whether it restated a connection.
    func contains(_ id: ConnectionID) -> Bool {
        places[id] != nil
    }

    /// Starts over: the reader fell behind again before the marker. The gap of a resync grows to the new one's end.
    mutating func startOver(_ newer: ObservationGap) {
        gap = gap.flatMap { ObservationGap(from: $0.from, to: max($0.to, newer.to), reason: newer.reason) }
        records = []
        places = [:]
        looked = nil
    }
}

/// One provider as the pipeline follows it: where its stream is, and the run it is written under.
struct FlowLane: Sendable {
    enum Phase: Sendable, Hashable {
        /// It is not subscribed to.
        case notSubscribed
        /// Its opening, or a resync, is under way.
        case restating
        /// Its opening is whole and waits for the store to give the run an identifier.
        case awaitingRun
        /// Its events are applied as they come.
        case live
        /// The store refused its run, so nothing of it can be stored.
        case givenUp
    }

    /// A run the store knows.
    struct Run: Sendable {
        let id: FlowRunID
        let run: FlowRun
    }

    var phase = Phase.notSubscribed
    var restated = FlowRestated()

    /// What the provider could tell when it was last subscribed to.
    var capabilities: ProviderCapabilities?

    /// When it was subscribed to, in store time.
    var subscribed: Date

    /// Store time less stream time, for the whole run.
    var offset = 0.0

    /// The run to open, while the lane waits for it.
    var opening: FlowRun?

    /// The run, once the store has it.
    var run: Run?

    /// How far the stream was applied, in store time.
    var reached: Date?

    /// The read-through of the last batch the store took.
    var committed: Date?

    /// The latest look taken, in store time.
    var latestLook: Date?

    /// Connections of before the person erased, whose later records are left out.
    var erased: Set<ConnectionID> = []

    /// The minutes of coverage not yet written, by their start.
    var coverage: [Int64: CoverageReading] = [:]

    /// The spans in which it was at one of its two limits as each was last handed over, in store time, by the reason
    /// they are stored with.
    var limited: [GapReason: ObservationGap] = [:]

    /// A stream's moment in store time.
    func storeTime(_ time: Date) -> Date {
        time.addingTimeInterval(offset)
    }

    /// A stream's gap in store time.
    func storeTime(_ gap: ObservationGap) -> ObservationGap? {
        ObservationGap(from: storeTime(gap.from), to: storeTime(gap.to), reason: gap.reason)
    }
}
