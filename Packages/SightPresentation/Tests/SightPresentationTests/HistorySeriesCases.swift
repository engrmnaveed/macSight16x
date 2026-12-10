// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightPresentation
import SightUI
import SightVitals
import Testing

/// The cases of `HistorySeriesTests`: what goes in, and what must come out.
extension HistorySeriesTests {
    /// What goes in and what must come out.
    struct Case: Sendable, CustomTestStringConvertible {
        var range: ChartRange = .last24Hours
        var now: TimeInterval = 140
        let stored: StoredHistory
        var tail: HistoryTail = Fix.tail([])
        let points: [Point]
        var lines: [[TimeInterval]]?
        var breaks: [[TimeInterval]] = []
        var recordedSince: TimeInterval?
        var missing: MissingHistory?
        var gaps: [ObservationGap] = []
        /// Whether the newest point is the sampler's own newest reading, so the series has its read interval.
        var held = true
        let about: String
        var testDescription: String {
            about
        }
    }

    // MARK: The store's buckets

    static let storeCases: [Case] = [
        Case(
            now: 0,
            stored: Fix.stored(
                .minute,
                Fix.buckets(from: -180, .minute, [Fix.summary(0.3), Fix.unknown, Fix.summary(0.4)])
            ),
            points: [Point(-150, 0.3), Point(-90, nil), Point(-30, 0.4)],
            lines: [[-150], [-30]], breaks: [[-120, -60]], recordedSince: -180, held: false,
            about: "a summary is a point at its bucket's midpoint, and an unknown bucket breaks the line"
        ),
        Case(
            now: 0,
            stored: Fix.stored(
                .minute,
                Fix.buckets(from: -180, .minute, [Fix.summary(0.3), .noReadDue, Fix.summary(0.4)])
            ),
            points: [Point(-150, 0.3), Point(-30, 0.4)],
            lines: [[-150, -30]], recordedSince: -180, held: false,
            about: "a bucket in which no read was due makes no point, and the line joins across it"
        ),
        Case(
            now: 0,
            stored: Fix.stored(
                .minute,
                Fix.buckets(from: -180, .minute, [Fix.summary(0.3), Fix.unknown, Fix.summary(0.4)]),
                gaps: [Fix.gap(-160, -70)]
            ),
            points: [Point(-150, 0.3), Point(-90, nil), Point(-30, 0.4)],
            lines: [[-150], [-30]], breaks: [[-120, -60]], recordedSince: -180, held: false,
            about: "a gap that starts inside a bucket: the buckets break the line, and the store's gap is not drawn"
        ),
        Case(
            now: 0,
            stored: Fix.stored(
                .minute,
                Fix.buckets(
                    from: -300,
                    .minute,
                    [Fix.unknown, Fix.unknown, Fix.summary(0.3), Fix.summary(0.4), Fix.summary(0.4)]
                )
            ),
            points: [Point(-150, 0.3), Point(-90, 0.4), Point(-30, 0.4)],
            lines: [[-150, -90, -30]], recordedSince: -180, held: false,
            about: "history younger than the range starts where it begins, with nothing to its left"
        ),
        Case(
            range: .last7Days,
            stored: Fix.stored(
                .quarterHour,
                Fix.buckets(from: -900, .quarterHour, [Fix.summary(0.2), Fix.summary(0.3)])
            ),
            points: [Point(-450, 0.2), Point(120, 0.3)],
            recordedSince: -900, held: false,
            about: "a stored bucket still being recorded is placed where its record ends, not at its midpoint"
        ),
        Case(
            stored: Fix.stored(
                .minute,
                Fix.buckets(from: 60, .minute, [Fix.summary(0.4), Fix.summary(0.5), Fix.summary(0.6)]),
                through: 240
            ),
            tail: Fix.tail([Fix.point(130, 0.7), Fix.point(135, 0.7), Fix.point(150, 0.9)]),
            points: [Point(90, 0.4), Point(140, 0.5)],
            recordedSince: 60, held: false,
            about: "after the clock was set back, no point is dated after now"
        ),
        Case(
            now: 0,
            stored: Fix.stored(.minute, Fix.buckets(from: -120, .minute, [Fix.summary(.nan), Fix.summary(0.4)])),
            points: [Point(-30, 0.4)],
            recordedSince: -60, held: false,
            about: "an average that is not a number is unknown, never a value"
        ),
    ]

    // MARK: The sampler's tail

    static let tailCases: [Case] = [
        Case(
            stored: Fix.stored(
                .minute,
                Fix.buckets(from: -120, .minute, [Fix.summary(0.4), Fix.summary(0.4), Fix.summary(0.45)])
            ),
            tail: Fix.tail(Fix.readings(from: 60, to: 139, 0.5)),
            points: [Point(-90, 0.4), Point(-30, 0.4), Point(30, 0.45), Point(90, 0.5), Point(139, 0.5)],
            lines: [[-90, -30, 30, 90, 139, 140]], recordedSince: -120,
            about: "the tail is stitched on by the minute; the minute in progress is at its newest reading, held"
        ),
        Case(
            range: .last7Days,
            stored: Fix.stored(
                .quarterHour,
                Fix.buckets(from: -1800, .quarterHour, [Fix.summary(0.2), Fix.summary(0.3)]),
                through: 60
            ),
            tail: Fix.tail(Fix.readings(from: -470, to: 135, every: 5, 0.6), interval: 5),
            points: [Point(-1350, 0.2), Point(-450, 0.3), Point(135, 0.6)],
            lines: [[-1350, -450, 135, 140]], recordedSince: -1800,
            about: "a week takes the store up to the first quarter hour the tail covers whole, then the tail"
        ),
        Case(
            stored: Fix.stored(.minute, []),
            tail: Fix.tail(
                [Fix.point(-239, 0.5), Fix.point(-121, 0.5), Fix.point(-2, 0.5), Fix.point(131, 0.5)],
                interval: 60,
                slowest: 60
            ),
            points: [
                Point(-210, 0.5),
                Point(-150, 0.5),
                Point(-30, 0.5),
                Point(30, nil),
                Point(90, nil),
                Point(131, 0.5),
            ],
            lines: [[-210, -150, -30], [131, 140]], breaks: [[0, 131]], recordedSince: -239,
            about: "a minute between two reads of a slow source had none due; between reads too far apart, unknown"
        ),
        Case(
            stored: Fix.stored(.minute, []),
            tail: Fix.tail(
                [Fix.point(-239, 0.5), Fix.point(-121, 0.5), Fix.point(-2, 0.5), Fix.point(131, 0.5)],
                gaps: [Fix.gap(-125, -121)],
                interval: 60,
                slowest: 60
            ),
            points: [
                Point(-210, 0.5),
                Point(-150, 0.5),
                Point(-90, nil),
                Point(-2, 0.5),
                Point(30, nil),
                Point(90, nil),
                Point(131, 0.5),
            ],
            lines: [[-210, -150], [-2], [131, 140]], breaks: [[-120, -2], [0, 131]], recordedSince: -239,
            about: "a gap that touches either read makes the minute between them unknown, as the store judges it;"
                + " the minute that ends the break is drawn where the break ends"
        ),
        Case(
            stored: Fix.stored(
                .minute,
                Fix.buckets(
                    from: -180,
                    .minute,
                    [Fix.summary(0.3), Fix.summary(0.4), Fix.summary(0.4), Fix.summary(0.45)]
                ),
                gaps: [Fix.gap(-80, -70)]
            ),
            tail: Fix.tail(Fix.readings(from: 60, to: 139, 0.5)),
            points: [
                Point(-150, 0.3), Point(-90, 0.4), Point(-30, 0.4), Point(30, 0.45), Point(90, 0.5), Point(139, 0.5),
            ],
            lines: [[-150, -90, -30, 30, 90, 139, 140]], recordedSince: -180,
            about: "a short gap inside a bucket the store holds as known does not break the line"
        ),
        Case(
            stored: Fix.stored(.minute, []),
            tail: Fix.tail(
                Fix.readings(from: 0, to: 59, 0.5) + Fix.readings(from: 120, to: 129, 0.5),
                gaps: [Fix.gap(60, 120), Fix.gap(129.5, 141)]
            ),
            points: [Point(30, 0.5), Point(90, nil), Point(129, 0.5)],
            lines: [[30], [129]], breaks: [[60, 120], [129.5, 140]], recordedSince: 0,
            gaps: [Fix.gap(129.5, 141)],
            about: "a gap over a whole minute breaks the line, and one still open stops the hold"
        ),
        Case(
            now: 120.5,
            stored: Fix.stored(.minute, []),
            tail: Fix.tail(Fix.readings(from: 0, to: 119, 0.5)),
            points: [Point(30, 0.5), Point(119, 0.5)],
            lines: [[30, 119, 120.5]], recordedSince: 0,
            about: "a minute just begun makes no point and no break, and the newest minute sits at its newest reading"
        ),
        Case(
            stored: Fix.stored(.minute, []),
            tail: Fix.tail(Fix.readings(from: 0, to: 138, 0.5) + [Fix.unknownPoint(139)]),
            points: [Point(30, 0.5), Point(90, 0.5), Point(138, 0.5), Point(139, nil)],
            lines: [[30, 90, 138]], breaks: [[139, 140]], recordedSince: 0,
            about: "a newest reading that gave nothing is kept, so nothing is held across it"
        ),
    ]
}

extension HistorySeriesTests {
    // MARK: The hour, each read

    static let hourCases: [Case] = [
        Case(
            range: .lastHour, stored: .notRead,
            tail: Fix.tail(
                Fix.readings(from: 0, to: 80, 0.5) + Fix.readings(from: 100, to: 139, 0.5),
                gaps: [Fix.gap(80.5, 100)]
            ),
            points: (0 ... 80).map { Point(Double($0), 0.5) } + (100 ... 139).map { Point(Double($0), 0.5) },
            breaks: [[80.5, 100]], recordedSince: 0, gaps: [Fix.gap(80.5, 100)],
            about: "an hour is the sampler's own readings, broken where it could not read"
        ),
        Case(
            range: .lastHour,
            stored: Fix.stored(
                .minute,
                Fix.buckets(from: -600, .minute, Array(repeating: Fix.summary(0.3), count: 10)),
                through: 0
            ),
            tail: Fix.tail(Fix.readings(from: 30.5, to: 139.5, 0.5)),
            points: stride(from: -570.0, through: -30, by: 60).map { Point($0, 0.3) } + [Point(0, nil)]
                + stride(from: 30.5, through: 139.5, by: 1).map { Point($0, 0.5) },
            breaks: [[0, 30.5]], recordedSince: -600,
            about: "an hour the sampler holds only part of takes the store before it, broken where neither has it"
        ),
        Case(
            range: .lastHour, stored: .unavailable,
            tail: Fix.tail(Fix.readings(from: 0, to: 139, 0.5)),
            points: (0 ... 139).map { Point(Double($0), 0.5) },
            recordedSince: 0, missing: .init(reason: .notOpen, shown: .since(Fix.at(0))),
            about: "an hour with no store says since when the sampler has read"
        ),
    ]

    // MARK: No store

    static let missingCases: [Case] = [
        Case(
            stored: .unavailable,
            tail: Fix.tail(Fix.readings(from: 0, to: 139, 0.5)),
            points: [Point(30, 0.5), Point(90, 0.5), Point(139, 0.5)],
            lines: [[30, 90, 139, 140]], recordedSince: 0, missing: .init(reason: .notOpen, shown: .since(Fix.at(0))),
            about: "a day with no store shows the sampler's tail and says since when"
        ),
        Case(
            range: .last30Days, stored: .readFailed,
            tail: Fix.tail(Fix.readings(from: 0, to: 139, 0.5)),
            points: [Point(139, 0.5)],
            lines: [[139, 140]], recordedSince: 0, missing: .init(reason: .notRead, shown: .since(Fix.at(0))),
            about: "thirty days whose read failed show the quarter hour in progress and say since when"
        ),
    ]
}
