// SPDX-License-Identifier: Apache-2.0

/// A report from the system about a flow, as numbers and cases.
struct ReportFacts: Sendable, Equatable {
    enum Event: Sendable, Equatable {
        case newFlow, dataDecision, flowClosed, statistics, other
    }

    enum Action: Sendable, Equatable {
        case allow, filterData, other
    }

    var event: Event
    var action: Action
    var key: FlowKey?
    var bytesIn: UInt64
    var bytesOut: UInt64

    init(event: Event, action: Action, key: FlowKey?, bytesIn: UInt64, bytesOut: UInt64) {
        self.event = event
        self.action = action
        self.key = key
        self.bytesIn = bytesIn
        self.bytesOut = bytesOut
    }

    /// A report as the system gives it, with byte counts that are signed numbers. A negative count is zero: the
    /// filter never traps on a number the system hands it.
    init(event: Event, action: Action, key: FlowKey?, inboundByteCount: Int, outboundByteCount: Int) {
        self.init(
            event: event, action: action, key: key,
            bytesIn: UInt64(clamping: inboundByteCount), bytesOut: UInt64(clamping: outboundByteCount)
        )
    }

    /// Whether the report gives a count in either direction.
    var hasCounts: Bool {
        bytesIn > 0 || bytesOut > 0
    }
}

extension ReportCounters {
    /// Counts a report by its event and its action.
    mutating func countKinds(_ report: ReportFacts) {
        switch report.event {
        case .newFlow: newFlow &+= 1
        case .dataDecision: dataDecision &+= 1
        case .flowClosed: flowClosed &+= 1
        case .statistics: statistics &+= 1
        case .other: otherEvent &+= 1
        }
        switch report.action {
        case .allow: actionAllow &+= 1
        case .filterData: actionFilterData &+= 1
        case .other: actionOther &+= 1
        }
    }

    /// Counts a statistics report of a flow, by its counts and by what the table keeps of the flow (`entry`, `nil` when
    /// it holds no such flow).
    mutating func countStatistics(_ report: ReportFacts, held entry: FlowTable.Entry?) {
        if report.hasCounts {
            statisticsWithBytes &+= 1
        } else {
            statisticsWithoutBytes &+= 1
        }
        guard let entry else {
            statisticsNotHeld &+= 1
            return
        }
        statisticsNotAsked &+= entry.asked ? 0 : 1
    }

    /// Counts a close by its counts and by what the table kept of the flow (`entry`, `nil` when it held no such flow).
    /// Without counts, a flow it held is in one of three parts, by what its statistics reports had given before.
    mutating func countClose(_ report: ReportFacts, held entry: FlowTable.Entry?) {
        if report.hasCounts {
            closedWithBytes &+= 1
        } else {
            closedWithoutBytes &+= 1
        }
        bytesIn &+= report.bytesIn
        bytesOut &+= report.bytesOut
        guard let entry else {
            closedUnmatched &+= 1
            return
        }
        closedMatched &+= 1
        bytesInByPort.add(entry.port, report.bytesIn)
        bytesOutByPort.add(entry.port, report.bytesOut)
        if report.hasCounts {
            return
        }
        if entry.counted {
            closedWithoutBytesAfterStatistics &+= 1
        } else if entry.asked {
            closedWithoutBytesNoStatistics &+= 1
        } else {
            closedWithoutBytesNotAsked &+= 1
        }
    }
}
