// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightFlows
import SightNet

extension SeededGenerator {
    /// Whether one chance in `count` came true.
    mutating func oneIn(_ count: Int) -> Bool {
        Int.random(in: 0 ..< count, using: &self) == 0
    }

    /// A whole number of quarter seconds, so that adding times up loses nothing.
    mutating func seconds(_ range: ClosedRange<Double>) -> Double {
        Double(Int.random(in: Int(range.lowerBound * 4) ... Int(range.upperBound * 4), using: &self)) / 4
    }
}

/// A made-up connection as it truly is, with its times in seconds of the pipeline's clock.
struct WorldFlow {
    var flow: MadeFlow
    let opens: Double
    let closes: Double
    /// When the looks cannot tell whether it is still open.
    let blinks: Range<Double>
    /// When the provider comes to know its other end.
    let farEndKnown: Double
}

/// A connection provider of a made-up world: one that looks every five seconds, or one with exact times. It reports
/// its connections as the contract has it, and when its reader falls behind it says so and restates everything. Every
/// stream it sends is held to the contract's own audit.
struct WorldProvider {
    /// A run of the stream under way, the opening or a resync.
    private struct Run {
        var reported: Set<ConnectionID> = []
        var latest: Date?
    }

    let capabilities: ProviderCapabilities
    private let flows: [WorldFlow]
    private let bufferLimit: Int

    /// The record of each open connection it has seen, by its place in `flows`.
    private var open: [Int: ObservedConnection] = [:]
    private var final: [ConnectionID: ObservedConnection] = [:]
    private var over: Set<Int> = []
    /// When it last looked or, with exact times, last reported.
    private(set) var latest: Double?

    // The subscription.
    private(set) var isSubscribed = false
    private var audit: ConnectionStreamAudit
    private var buffer: [ConnectionEvent] = []
    private var isBehind = false
    private var held: Set<ConnectionID> = []
    private var lastMoment: Date?
    private var run: Run?
    /// What it broke, in any of its streams.
    private(set) var violations: [ConnectionStreamAudit.Violation] = []

    init(_ capabilities: ProviderCapabilities, _ flows: [WorldFlow], bufferLimit: Int) {
        self.capabilities = capabilities
        self.flows = flows
        self.bufferLimit = bufferLimit
        audit = ConnectionStreamAudit(capabilities: capabilities)
    }

    var hasLooks: Bool {
        capabilities.interval != nil
    }

    /// How long until it looks or reports again.
    var step: Double {
        hasLooks ? 5 : 1
    }

    var isIdle: Bool {
        buffer.isEmpty && !isBehind
    }

    // MARK: - What it sees

    /// Looks, or with exact times reports what happened since.
    mutating func look(at time: Double, _ random: inout SeededGenerator) {
        var events: [(moment: Double, event: ConnectionEvent)] = []
        for place in flows.indices where !over.contains(place) && flows[place].opens <= time {
            events += look(at: place, time, &random)
        }
        latest = time
        if hasLooks {
            events.append((time, .lookedAt(CoreBench.streamTime(time))))
        } else {
            events.sort { $0.moment < $1.moment }
        }
        send(events.map(\.event))
    }

    private mutating func look(
        at place: Int,
        _ time: Double,
        _ random: inout SeededGenerator
    ) -> [(moment: Double, event: ConnectionEvent)] {
        guard let record = open[place] else {
            return first(place, time)
        }
        if flows[place].closes <= time {
            return [finish(place, record, time)]
        }
        let next = seenAgain(place, record, time, &random)
        open[place] = next
        var unchanged = record
        unchanged.lastSeen = next.lastSeen
        // A sighting alone sends nothing.
        return unchanged == next ? [] : [(time, .updated(next))]
    }

    /// Its first record, unless it was over before a look could see it. With exact times it may have ended since.
    private mutating func first(_ place: Int, _ time: Double) -> [(moment: Double, event: ConnectionEvent)] {
        let flow = flows[place]
        guard !hasLooks || flow.closes > time else {
            over.insert(place)
            return []
        }
        var made = flow.flow
        made.firstSeen = hasLooks ? time : flow.opens
        if flow.farEndKnown > made.firstSeen {
            made.remote = .unknown(.notReported)
        }
        let record = made.record()
        open[place] = record
        let appeared = (moment: made.firstSeen, event: ConnectionEvent.appeared(record))
        return flow.closes > time ? [appeared] : [appeared, finish(place, record, time)]
    }

    private mutating func finish(
        _ place: Int,
        _ record: ObservedConnection,
        _ time: Double
    ) -> (moment: Double, event: ConnectionEvent) {
        let end = hasLooks ? time : flows[place].closes
        var record = record
        record.end = ConnectionEnd(time: CoreBench.streamTime(end), isExact: !hasLooks)
        if !hasLooks {
            record.lastSeen = CoreBench.streamTime(end)
        }
        open[place] = nil
        over.insert(place)
        final[record.id] = record
        return (end, .ended(record))
    }

    private func seenAgain(
        _ place: Int,
        _ record: ObservedConnection,
        _ time: Double,
        _ random: inout SeededGenerator
    ) -> ObservedConnection {
        var record = record
        if hasLooks, flows[place].blinks.contains(time) {
            record.sighted = false
            return record
        }
        record.sighted = hasLooks ? true : nil
        record.lastSeen = CoreBench.streamTime(time)
        if flows[place].farEndKnown <= time {
            record.remote = flows[place].flow.remote
        }
        if case let .known(bytes) = record.bytes, random.oneIn(3) {
            record.bytes = .known(ByteCounts(sent: bytes.sent + 10, received: bytes.received + 100))
        }
        return record
    }

    // MARK: - What it sends

    /// A new subscription, which starts with an opening.
    mutating func subscribe() {
        isSubscribed = true
        audit = ConnectionStreamAudit(capabilities: capabilities)
        held = []
        lastMoment = nil
        isBehind = false
        run = Run()
        buffer = restated()
    }

    /// The stream ends, with whatever was not read of it.
    mutating func endStream() {
        isSubscribed = false
        buffer = []
        isBehind = false
        violations += audit.violations
    }

    private mutating func send(_ events: [ConnectionEvent]) {
        guard isSubscribed, !isBehind else { return }
        buffer += events
        if buffer.count > bufferLimit {
            buffer = []
            isBehind = true
        }
    }

    /// The next event its reader gets, if there is one.
    mutating func next(_ random: inout SeededGenerator) -> ConnectionEvent? {
        guard isSubscribed else { return nil }
        if isBehind {
            isBehind = false
            buffer = resync(&random)
        }
        guard !buffer.isEmpty else { return nil }
        let event = buffer.removeFirst()
        audit.check(event)
        note(event)
        return event
    }

    private func resync(_ random: inout SeededGenerator) -> [ConnectionEvent] {
        let now = CoreBench.streamTime(latest ?? 0)
        let from = lastMoment ?? now
        guard let gap = ObservationGap(from: from, to: max(from, now), reason: .subscriberFellBehind) else { return [] }
        // What closed meanwhile is ended here, or left out when its final record is gone.
        let ended = held.sorted { $0.rawValue.uuidString < $1.rawValue.uuidString }
            .compactMap { final[$0] }
            .filter { _ in !random.oneIn(3) }
        return [.gap(gap)] + ended.map { .ended($0) } + restated()
    }

    /// Everything open, the latest look, and the marker.
    private func restated() -> [ConnectionEvent] {
        let records = open.keys.sorted().compactMap { open[$0] }
        let look = hasLooks ? latest.map { [ConnectionEvent.lookedAt(CoreBench.streamTime($0))] } : nil
        return records.map { .appeared($0) } + (look ?? []) + [.resynchronized]
    }

    /// Follows what its reader knows: the connections it holds open, and the last moment it was given.
    private mutating func note(_ event: ConnectionEvent) {
        switch event {
        case let .appeared(record), let .updated(record):
            moved(to: record.lastSeen)
            if run != nil {
                run?.reported.insert(record.id)
            } else {
                held.insert(record.id)
            }
        case let .ended(record):
            moved(to: record.end?.time ?? record.lastSeen)
            if run == nil {
                held.remove(record.id)
            }
        case let .lookedAt(time):
            moved(to: time)
        case let .gap(gap):
            lastMoment = max(lastMoment ?? gap.to, gap.to)
            run = Run()
        case .resynchronized:
            held = run?.reported ?? held
            lastMoment = [lastMoment, run?.latest].compactMap(\.self).max()
            run = nil
        }
    }

    private mutating func moved(to time: Date) {
        if let carried = run?.latest ?? run.map({ _ in time }) {
            run?.latest = max(carried, time)
        } else {
            lastMoment = max(lastMoment ?? time, time)
        }
    }
}
