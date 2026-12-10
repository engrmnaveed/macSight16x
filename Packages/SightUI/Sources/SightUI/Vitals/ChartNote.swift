// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// What a chart says about the history it does not draw (M1-13 plan §2, §3): where its record begins when that is
/// inside the window, that older history could not be had, and where its line breaks.
///
/// Worked out with the chart's series (`HistorySeries` in SightPresentation); the views only put it into words. A
/// break is a stretch in which nothing was read, between two stretches in which something was, or after the last of
/// them: the line draws nothing there, no baseline and no zero, and the words say when. A chart never names why
/// nothing was read: a gap's reason is not shown.
public struct ChartNote: Sendable, Hashable {
    /// When the chart's record begins, when that is after the start of its window: the line starts there, with
    /// nothing to its left.
    public let recordedSince: Date?

    /// Why history from before the sampler's readings is missing, and what the chart shows instead, if it is.
    public let missingHistory: MissingHistory?

    /// The stretches in which the line is broken, oldest first.
    public let breaks: [DateInterval]

    /// Whether the newest break lasts until now: nothing known was read after it began.
    public let endsInBreak: Bool

    /// Makes a note. Breaks are put in time order; with none, the line does not end in one.
    public init(
        recordedSince: Date? = nil,
        missingHistory: MissingHistory? = nil,
        breaks: [DateInterval] = [],
        endsInBreak: Bool = false
    ) {
        self.recordedSince = recordedSince
        self.missingHistory = missingHistory
        self.breaks = breaks.sorted { $0.start < $1.start }
        self.endsInBreak = endsInBreak && !breaks.isEmpty
    }

    /// A note that says nothing.
    public static let none = ChartNote()

    /// Whether the line has a break, so the view shows `breakExplanation` under the grid.
    public var hasBreaks: Bool {
        !breaks.isEmpty
    }

    /// The sentence shown once under the grid while any chart in view has a break.
    public static var breakExplanation: String {
        ChartText.breakExplanation
    }

    /// How many breaks VoiceOver reads with their times, the newest; the ones before them are counted.
    public static let spokenBreakLimit = 3

    /// The caption under the chart, or `nil`: that history could not be had ("Sight couldn't open its history, so only
    /// the last hour is shown."), or else where the record begins ("Recorded since 9:14 AM", "Recorded since Dec 9").
    public func caption(now: Date, formatter: SightFormatter) -> String? {
        if let missingHistory {
            return missingHistory.reason == .notOpen ? ChartText.historyNotOpen : ChartText.historyNotRead
        }
        guard let recordedSince else { return nil }
        guard formatter.calendar.isDate(recordedSince, inSameDayAs: now) else {
            return ChartText.recordedSince(formatter.day(recordedSince, now: now, context: .middleOfSentence))
        }
        return ChartText.recordedSince(formatter.clockTime(recordedSince))
    }

    /// The breaks as VoiceOver reads them after the chart's values, or `nil` with none: "No readings from 1:10 AM to
    /// 6:55 AM.", "No readings since 9:55 AM." for one that lasts until now. Only the newest `spokenBreakLimit` are
    /// read with their times; the ones before them are counted first ("2 earlier breaks.").
    public func spokenBreaks(now: Date, formatter: SightFormatter) -> String? {
        guard hasBreaks else { return nil }
        let read = breaks.suffix(Self.spokenBreakLimit)
        let earlier = breaks.count - read.count
        let counted = earlier > 0 ? [ChartText.earlierBreaks(formatter.count(earlier), isOne: earlier == 1)] : []
        let sentences = read.map { gap in
            let from = ChartText.moment(gap.start, now: now, formatter: formatter)
            // A break that reaches now, within the second a reading takes to arrive, is still going on.
            guard now.timeIntervalSince(gap.end) >= 1 else { return ChartText.noReadingsSince(from) }
            return ChartText.noReadings(from: from, to: ChartText.moment(gap.end, now: now, formatter: formatter))
        }
        return (counted + sentences).joined(separator: " ")
    }
}

extension ChartNote: Codable {
    private enum CodingKeys: String, CodingKey {
        case recordedSince
        case missingHistory
        case breaks
        case endsInBreak
    }

    /// Decodes a note and keeps the initializer's rules: breaks in time order, and no break to end in with none.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            recordedSince: container.decodeIfPresent(Date.self, forKey: .recordedSince),
            missingHistory: container.decodeIfPresent(MissingHistory.self, forKey: .missingHistory),
            breaks: container.decodeIfPresent([DateInterval].self, forKey: .breaks) ?? [],
            endsInBreak: container.decodeIfPresent(Bool.self, forKey: .endsInBreak) ?? false
        )
    }

    /// Encodes what the note says.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(recordedSince, forKey: .recordedSince)
        try container.encodeIfPresent(missingHistory, forKey: .missingHistory)
        try container.encode(breaks, forKey: .breaks)
        try container.encode(endsInBreak, forKey: .endsInBreak)
    }
}
