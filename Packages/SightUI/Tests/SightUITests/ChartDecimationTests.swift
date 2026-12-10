// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightUI
import Testing

/// Decimation for drawing (M1-13 plan §3): at most the first, lowest, highest and last reading of each line in each
/// pixel column, in time order, and never a line joined across a break.
struct ChartDecimationTests {
    private static let window = DateInterval(start: Date(timeIntervalSince1970: 1_796_202_120), duration: 3600)

    private static func reading(_ seconds: TimeInterval, _ value: Double) -> VitalSeries.Reading {
        VitalSeries.Reading(time: window.start.addingTimeInterval(seconds), value: value)
    }

    private static func line(_ pairs: [(TimeInterval, Double)]) -> [VitalSeries.Reading] {
        pairs.map { reading($0.0, $0.1) }
    }

    // MARK: One column

    /// One line in one column, and what is kept of it.
    struct Case: Sendable, CustomTestStringConvertible {
        let values: [Double]
        let kept: [Int]
        let note: String
        var testDescription: String {
            note
        }
    }

    @Test(arguments: [
        Case(values: [5, 2, 9, 1, 7, 3, 8, 4], kept: [0, 2, 3, 7], note: "first, highest, lowest, last"),
        Case(values: [5, 9, 1, 4], kept: [0, 1, 2, 3], note: "highest before lowest stays in time order"),
        Case(values: [1, 4, 9, 6], kept: [0, 2, 3], note: "the first is the lowest"),
        Case(values: [4, 9, 6, 1], kept: [0, 1, 3], note: "the last is the lowest"),
        Case(values: [3, 1, 7, 1, 7, 2], kept: [0, 1, 2, 5], note: "ties keep the first of them"),
        Case(values: [6, 6, 6, 6], kept: [0, 3], note: "a flat stretch keeps its ends"),
        Case(values: [6], kept: [0], note: "a lone reading stays a dot"),
        Case(values: [6, 2], kept: [0, 1], note: "two readings stay"),
    ])
    func `a column keeps its first, lowest, highest and last`(test: Case) {
        // Every reading falls in the first of 100 columns of an hour: 36 seconds.
        let line = test.values.enumerated().map { Self.reading(Double($0.offset), $0.element) }
        let kept = ChartDecimation.decimate([line], in: Self.window, columns: 100)
        #expect(kept == [test.kept.map { line[$0] }])
    }

    @Test func `lines in one column are never joined`() {
        let first = Self.line([(1, 4), (2, 5), (3, 1)])
        let second = Self.line([(10, 8), (11, 2), (12, 7), (13, 6), (14, 3)])
        let kept = ChartDecimation.decimate([first, second], in: Self.window, columns: 10)
        #expect(kept == [first, [second[0], second[1], second[4]]])
    }

    @Test func `a reading at now falls in the last column`() {
        #expect(ChartDecimation.column(of: Self.window.end, in: Self.window, columns: 550) == 549)
        #expect(ChartDecimation.column(of: Self.window.start, in: Self.window, columns: 550) == 0)
        let beforeStart = Self.window.start.addingTimeInterval(-10)
        #expect(ChartDecimation.column(of: beforeStart, in: Self.window, columns: 550) == 0)
    }

    @Test func `fewer than one column is one column`() {
        let line = Self.line([(0, 5), (900, 2), (1800, 9), (3600, 4)])
        #expect(ChartDecimation.decimate([line], in: Self.window, columns: 0) == [line])
        #expect(ChartDecimation.decimate([line], in: Self.window, columns: -3) == [line])
    }

    /// Ruling C9: no column count traps, however large: every reading keeps its own column and the ends stay.
    @Test(arguments: [Int.max, Int.max / 4 + 1, Int.max / 2, Int.min])
    func `no column count traps`(columns: Int) {
        let line = (0 ... 3600).map { Self.reading(Double($0), Double($0 % 7)) }
        let kept = ChartDecimation.decimate([line], in: Self.window, columns: columns)
        #expect(kept.first?.first == line.first && kept.first?.last == line.last)
        let last = max(columns, 1) - 1
        #expect(ChartDecimation.column(of: Self.window.end, in: Self.window, columns: columns) == last)
        #expect(ChartDecimation.column(of: Self.window.start, in: Self.window, columns: columns) == 0)
        let later = Self.window.end.addingTimeInterval(1e9)
        #expect(ChartDecimation.column(of: later, in: Self.window, columns: columns) == last)
    }

    /// A metric's lines, as a chart draws them, break at a gap; decimated, they stay two lines.
    @Test func `a metric's lines stay broken where the series breaks`() throws {
        let points = (0 ..< 3600).map { VitalPoint(
            time: Self.window.start.addingTimeInterval(Double($0)),
            reading: .known(0.5)
        ) }
        let gap = try #require(ObservationGap(
            from: Self.window.start.addingTimeInterval(1800.5),
            to: Self.window.start.addingTimeInterval(1801),
            reason: .sourceFailed
        ))
        let metric = VitalMetric(
            unit: .fraction,
            availability: .available,
            series: VitalSeries(readInterval: 1, points: points, gaps: [gap])
        )
        let lines = ChartDecimation.lines(of: metric, in: Self.window, columns: 550)
        #expect(lines.count == 2)
        #expect(lines.first?.last?.time == Self.window.start.addingTimeInterval(1800))
        #expect(lines.last?.first?.time == Self.window.start.addingTimeInterval(1801))
    }

    // MARK: Every width

    /// Seeded random lines: runs of readings at random times with random values, broken at random places. At every
    /// width from 1 to 2,000 columns, each line keeps its ends and every column keeps its first, lowest, highest and
    /// last reading, at most four, so the drawn lowest and highest of each column equal the data's.
    @Test func `every extreme and every break survives at every width`() {
        var random = SplitMix64(seed: 0x5167_4854_2026_1213)
        let lines = Self.randomLines(&random, readings: 3600)
        for columns in 1 ... 2000 {
            let kept = ChartDecimation.decimate(lines, in: Self.window, columns: columns)
            Self.check(kept, against: lines, columns: columns)
        }
    }

    @Test(arguments: [1, 2, 3, 7, 550, 1999] as [UInt64])
    func `every extreme survives for other seeds`(seed: UInt64) {
        var random = SplitMix64(seed: seed)
        let lines = Self.randomLines(&random, readings: 5000)
        for columns in [1, 2, 13, 550, 1100, 2000, 7200] {
            Self.check(
                ChartDecimation.decimate(lines, in: Self.window, columns: columns),
                against: lines,
                columns: columns
            )
        }
    }

    private static func randomLines(_ random: inout SplitMix64, readings: Int) -> [[VitalSeries.Reading]] {
        let times = (0 ..< readings).map { _ in random.unit() * 3600 }.sorted()
        var lines: [[VitalSeries.Reading]] = [[]]
        for time in times {
            if random.unit() < 0.01, !(lines.last?.isEmpty ?? true) {
                lines.append([])
            }
            // A value drawn from a few levels, so ties happen.
            let value = (random.unit() * 20).rounded() / 4
            lines[lines.count - 1].append(reading(time, value))
        }
        return lines.filter { !$0.isEmpty }
    }

    private static func check(_ kept: [[VitalSeries.Reading]], against lines: [[VitalSeries.Reading]], columns: Int) {
        let problem = problem(kept, against: lines, columns: columns)
        #expect(problem == nil, "\(columns) columns: \(problem ?? "")")
    }

    /// What is wrong with a decimation, or `nil`: checked without an expectation per column, so 2,000 widths stay fast.
    private static func problem(
        _ kept: [[VitalSeries.Reading]],
        against lines: [[VitalSeries.Reading]],
        columns: Int
    ) -> String? {
        guard kept.count == lines.count else { return "a line was joined or lost" }
        for (index, (line, decimated)) in zip(lines, kept).enumerated() {
            guard decimated.first == line.first, decimated.last == line.last else { return "line \(index) lost an end" }
            guard isSubsequence(decimated, of: line) else { return "line \(index) has a reading made up or moved" }
            let original = columnSummaries(line, columns: columns)
            let drawn = columnSummaries(decimated, columns: columns)
            guard original.map(\.extremes) == drawn.map(\.extremes) else {
                return "line \(index) lost a column's first, lowest, highest or last reading"
            }
            if let crowded = drawn.first(where: { $0.count > 4 }) {
                return "line \(index) keeps \(crowded.count) readings in column \(crowded.extremes.column)"
            }
        }
        return nil
    }

    /// A column's first, lowest, highest and last value, and how many readings it has.
    private struct ColumnSummary {
        let extremes: ColumnExtremes
        let count: Int
    }

    /// A line's columns, in order: its readings are in time order, so each column's are next to one another.
    private static func columnSummaries(_ line: [VitalSeries.Reading], columns: Int) -> [ColumnSummary] {
        var summaries: [ColumnSummary] = []
        var start = 0
        while start < line.count {
            let column = ChartDecimation.column(of: line[start].time, in: window, columns: columns)
            var end = start
            while end + 1 < line.count,
                  ChartDecimation.column(of: line[end + 1].time, in: window, columns: columns) == column
            {
                end += 1
            }
            let values = line[start ... end].map(\.value)
            summaries.append(ColumnSummary(
                extremes: ColumnExtremes(
                    column: column,
                    first: line[start],
                    last: line[end],
                    lowest: values.min() ?? .nan,
                    highest: values.max() ?? .nan
                ),
                count: end - start + 1
            ))
            start = end + 1
        }
        return summaries
    }

    private static func isSubsequence(_ part: [VitalSeries.Reading], of whole: [VitalSeries.Reading]) -> Bool {
        var index = whole.startIndex
        for reading in part {
            guard let found = whole[index...].firstIndex(of: reading) else { return false }
            index = found + 1
        }
        return true
    }
}

/// A column of a line: which, its first and last readings, and its lowest and highest values.
private struct ColumnExtremes: Equatable {
    let column: Int
    let first: VitalSeries.Reading
    let last: VitalSeries.Reading
    let lowest: Double
    let highest: Double
}

/// A small seeded generator, so a random test fails the same way every time.
struct SplitMix64: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }

    /// A number from 0 up to, not including, 1.
    mutating func unit() -> Double {
        Double(next() >> 11) / Double(1 << 53)
    }
}
