// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightFlows
import SightNet

/// The gaps of a stored day as the pages are told of them: those the store holds, and the time before Sight first ran.
struct DayGaps {
    /// What tells one gap from another: a gap that is still growing is stored again under the same one.
    struct Key: Hashable {
        /// The source, or `nil` for the time before any source was read.
        let source: ConnectionProviderID?
        let stream: StreamKind
        let from: Date
        let reason: Observed<GapReason>
    }

    /// The gaps, each once.
    let all: [Key: StreamGap]

    /// The gaps of a day that began at `midnight`, or at the last erase if that was later.
    init(of frame: FlowDayFrame, midnight: Date) {
        var all: [Key: StreamGap] = [:]
        for gap in frame.gaps {
            let key = Key(source: gap.source, stream: gap.stream.kind, from: gap.from, reason: gap.reason)
            let reason = frame.knownReason(of: gap)
            let told = StreamGap(stream: gap.stream.kind, from: gap.from, to: gap.to, reason: reason)
            if let told, all[key].map({ $0.to < told.to }) ?? true {
                all[key] = told
            }
        }
        if let firstRun = frame.earliestRun,
           let before = ObservationGap.beforeFirstRun(
               midnight: midnight,
               firstRun: firstRun,
               erased: frame.lastErased
           )
        {
            // Neither stream was read then, as in the time between two runs.
            for stream in [StreamKind.connections, .processes] {
                let key = Key(source: nil, stream: stream, from: before.from, reason: .known(before.reason))
                all[key] = StreamGap(stream: stream, gap: before)
            }
        }
        self.all = all
    }

    /// When a source stopped observing connections before a time inside one of its gaps, or `nil` when the time lies
    /// in none. Gaps that follow each other without a break, as at a start that was held up, are one time.
    func start(before time: Date, of source: ConnectionProviderID) -> Date? {
        var start: Date?
        let gaps = all.filter { $0.key.source == source && $0.key.stream == .connections }.values
        for gap in gaps.sorted(by: { ($0.to, $0.from) > ($1.to, $1.from) }) where gap.from <= time {
            if gap.to >= start ?? time {
                start = min(gap.from, start ?? gap.from)
            }
        }
        return start
    }
}

private extension FlowDayFrame {
    /// Why a stored gap was one, as far as it may be said.
    ///
    /// The store has one word, "not running", for two things: the time between two runs of a source, and a look that
    /// came late inside one, as after a night's sleep. Sight was running through the second. So it is said only of a
    /// gap that no run of the source goes through; and while a run of the day cannot be read, of none.
    func knownReason(of gap: FlowGapRecord) -> Observed<GapReason> {
        guard gap.reason == .known(.notRunning) else { return gap.reason }
        let isInsideRun = runs.contains { record in
            record.run.source == gap.source && record.run.started <= gap.from
                && record.progress.ended.map { $0 >= gap.to } ?? true
        }
        return isInsideRun || unreadable > 0 ? .unknown(.notReported) : gap.reason
    }
}

private extension FlowStream {
    var kind: StreamKind {
        switch self {
        case .connections: .connections
        case .processes: .processes
        }
    }
}
