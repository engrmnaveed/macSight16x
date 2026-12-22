// SPDX-License-Identifier: Apache-2.0

@testable import S1Shared

/// When the exchanges of one held connection are due: at the start, then at a fixed pace, up to the end of the run.
struct HoldSchedule: Sendable, Equatable {
    let startNs: UInt64
    let paceNs: UInt64
    /// How many exchanges are due in all: at least two, the first and the last.
    let count: Int

    init(startNs: UInt64, durationNs: UInt64, paceNs: UInt64) {
        self.startNs = startNs
        self.paceNs = max(1, min(paceNs, durationNs))
        count = Int(clamping: durationNs / self.paceNs) + 1
    }

    /// When exchange `index` is due.
    func dueNs(_ index: Int) -> UInt64 {
        startNs + UInt64(max(0, index)) * paceNs
    }

    /// The exchange to make after `index`, at `nowNs`: the first not yet due. Those whose time passed while an
    /// exchange waited are left out rather than made in a rush, but never the last, which shows that the connection
    /// was open at the end of the run. Nil after the last.
    func next(after index: Int, nowNs: UInt64) -> Int? {
        guard index + 1 < count else {
            return nil
        }
        let passed = nowNs > startNs ? Int(clamping: (nowNs - startNs + paceNs - 1) / paceNs) : 0
        return min(max(index + 1, passed), count - 1)
    }
}

/// The counts of one held connection while it is held.
struct HoldTally: Sendable {
    private(set) var startNs: UInt64
    /// When the last exchange that finished did.
    private var lastEndNs: UInt64?
    /// The connection as the report holds it: not connected until `end` says otherwise.
    var record: HoldConnection

    /// A loopback connection of a shape, whose two ends the lab both sees.
    init(_ shape: Hold.Shape, _ schedule: HoldSchedule) {
        startNs = schedule.startNs
        record = HoldConnection(
            family: shape.family, idle: shape.idle, firstToClose: shape.firstToClose, exchangesPlanned: schedule.count,
            serverReceivedBytes: 0, serverSentBytes: 0
        )
    }

    /// The remote connection, whose far end the lab does not see.
    init(remote schedule: HoldSchedule) {
        startNs = schedule.startNs
        record = HoldConnection(
            family: .other, idle: false, firstToClose: .client, exchangesPlanned: schedule.count
        )
    }

    mutating func serverReceived(_ count: UInt64) {
        record.serverReceivedBytes = (record.serverReceivedBytes ?? 0) + count
    }

    mutating func serverSent(_ count: UInt64) {
        record.serverSentBytes = (record.serverSentBytes ?? 0) + count
    }

    /// Counts an exchange that finished.
    mutating func exchanged(beganNs: UInt64, endedNs: UInt64) {
        record.exchangesMade += 1
        let took = endedNs > beganNs ? endedNs - beganNs : 0
        if took > record.longestExchangeNs {
            record.longestExchangeNs = took
            record.longestExchangeAtMs = Nanoseconds.asMilliseconds(beganNs > startNs ? beganNs - startNs : 0)
        }
        if let lastEndNs, endedNs > lastEndNs {
            record.longestGapNs = max(record.longestGapNs, endedNs - lastEndNs)
        }
        lastEndNs = endedNs
    }

    /// Says how the connection's run ended, and how long it had been open.
    mutating func end(_ ending: LoopbackSocket.Ending, openNs: UInt64) {
        record.openNs = openNs
        switch ending {
        case .finished: record.outcome = .lived
        case .closedByPeer: record.outcome = .closedByPeer
        case .timedOut: record.outcome = .stalled
        case let .failed(number):
            record.outcome = .failed
            record.errorCode = number
        }
    }
}
