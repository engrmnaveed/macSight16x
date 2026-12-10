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

    /// The caption under the chart, or `nil`. When history could not be had it says what the chart shows instead: the
    /// last hour only when the sampler holds it ("Sight couldn't open its history, so only the last hour is shown."),
    /// otherwise since when Sight has read ("…, so this chart shows only what it has read since 10:03 AM."), or that it
    /// has read nothing yet. Otherwise it says where the record begins ("Recorded since 9:14 AM", "Recorded since Dec
    /// 9"). A time inside the last hour is a clock time, not "3 min ago": the caption is not redrawn every second.
    public func caption(now: Date, formatter: SightFormatter) -> String? {
        if let missingHistory {
            return Self.caption(missingHistory, now: now, formatter: formatter)
        }
        guard let recordedSince else { return nil }
        guard formatter.calendar.isDate(recordedSince, inSameDayAs: now) else {
            return ChartText.recordedSince(formatter.day(recordedSince, now: now, context: .middleOfSentence))
        }
        return ChartText.recordedSince(formatter.clockTime(recordedSince))
    }

    private static func caption(_ missing: MissingHistory, now: Date, formatter: SightFormatter) -> String {
        let notOpen = missing.reason == .notOpen
        switch missing.shown {
        case .lastHour:
            return notOpen ? ChartText.historyNotOpen : ChartText.historyNotRead
        case let .since(time):
            let moment = ChartText.moment(time, now: now, formatter: formatter)
            return notOpen ? ChartText.historyNotOpen(since: moment) : ChartText.historyNotRead(since: moment)
        case .nothing:
            return notOpen ? ChartText.historyNotOpenNothingRead : ChartText.historyNotReadNothingRead
        }
    }

    /// The breaks as VoiceOver reads them after the chart's values, or `nil` with none. A break a reading ended reads
    /// "No readings from 1:10 AM to 6:55 AM.", however recent that reading; one shorter than a minute, or whose two
    /// times read the same across a change of clock, is said with its length (`SightFormatter.duration(_:)`, a part
    /// second counted as one): "No readings for 12 seconds at 6:51 PM."; the newest, when nothing known came after it,
    /// reads "No readings since 9:55 AM.". Only the newest `spokenBreakLimit` are read with their times; the ones
    /// before them are counted first ("2 earlier breaks.").
    public func spokenBreaks(now: Date, formatter: SightFormatter) -> String? {
        guard hasBreaks else { return nil }
        let read = breaks.suffix(Self.spokenBreakLimit)
        let earlier = breaks.count - read.count
        let counted = earlier > 0 ? [ChartText.earlierBreaks(formatter.count(earlier), isOne: earlier == 1)] : []
        let sentences = read.enumerated().map { index, gap in
            let from = ChartText.moment(gap.start, now: now, formatter: formatter)
            if endsInBreak, index == read.count - 1 {
                return ChartText.noReadingsSince(from)
            }
            let to = ChartText.moment(gap.end, now: now, formatter: formatter)
            guard gap.duration < 60 || to == from else { return ChartText.noReadings(from: from, to: to) }
            let length = formatter.duration(.seconds(max(gap.duration, 1)))
            return ChartText.noReadings(for: length, at: from)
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
