// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

// Sample data and previews are for debug builds: previews and tests. A release build has neither.
#if DEBUG
    /// The shapes of the sample charts: the frames' polylines for the hour, and a daily wave for longer ranges.
    extension SystemSamples {
        // MARK: Curves

        /// One line's history: the frame's polyline for the hour (x from 0 to 276, y from the top of the chart's 56),
        /// and a wave of its own for the longer ranges, both as a height from 0 to 1.
        struct Curve {
            /// The frame's polyline.
            let frame: [(Double, Double)]
            /// Where the wave sits and how far it swings, as heights.
            let band: ClosedRange<Double>
            /// Makes two curves of the same shape differ.
            let seed: Double

            /// The value that a height of 1 stands for when the curve ends at a value: the frames' charts have no
            /// axis, so each curve is scaled to end at the value now.
            func top(endingAt value: Double) -> Double {
                let end = Self.piecewise(frame, at: 1)
                return end > 0 ? value / end : value
            }

            /// The height at a share of the range, from 0 at its start to 1 at now.
            func height(at share: Double, range: ChartRange) -> Double {
                let end = Self.piecewise(frame, at: 1)
                guard range != .lastHour else { return Self.piecewise(frame, at: share) }
                // A daily wave, as many cycles across the range as it has days, with smaller bumps in it.
                let days = max(range.duration / 86400, 1)
                let turn = 2 * Double.pi * days * share
                let wave = 0.5 + 0.28 * sin(turn + seed) + 0.12 * sin(turn * 3.1 + seed * 2.3)
                    + 0.04 * sin(turn * 11 + seed * 5.1)
                let mixed = band.lowerBound + (band.upperBound - band.lowerBound) * wave
                // The wave comes to the value now over the last 3% of the range.
                let blend = min(max((share - 0.97) / 0.03, 0), 1)
                return mixed * (1 - blend) + end * blend
            }

            private static func piecewise(_ shape: [(Double, Double)], at share: Double) -> Double {
                let across = share * 276
                let index = shape.lastIndex { $0.0 <= across } ?? 0
                let start = shape[index]
                let end = index + 1 < shape.count ? shape[index + 1] : start
                let along = end.0 > start.0 ? (across - start.0) / (end.0 - start.0) : 0
                return (56 - (start.1 + (end.1 - start.1) * along)) / 56
            }
        }

        static let cpuCurve = Curve(
            frame: [
                (0, 40), (23, 38), (46, 42), (69, 30), (92, 34), (115, 22), (138, 28), (161, 36), (184, 31),
                (207, 38), (230, 33), (253, 40), (276, 43),
            ],
            band: 0.08 ... 0.6,
            seed: 0.4
        )
        static let memoryCurve = Curve(
            frame: [(0, 24), (46, 23.6), (92, 23.2), (138, 22.6), (184, 22.2), (230, 22), (276, 21.8)],
            band: 0.5 ... 0.66,
            seed: 1.7
        )
        static let receivedCurve = Curve(
            frame: [
                (0, 46), (23, 42), (46, 36), (69, 40), (92, 30), (115, 34), (138, 26), (161, 30), (184, 20),
                (207, 12), (230, 22), (253, 14), (276, 18),
            ],
            band: 0.05 ... 0.9,
            seed: 2.9
        )
        static let sentCurve = Curve(
            frame: [
                (0, 52), (23, 51), (46, 50), (69, 51), (92, 49), (115, 50), (138, 49), (161, 50), (184, 51),
                (207, 49), (230, 50), (253, 49), (276, 50),
            ],
            band: 0.04 ... 0.16,
            seed: 4.1
        )
        static let readCurve = Curve(
            frame: [
                (0, 48), (31, 46), (61, 38), (92, 44), (123, 32), (153, 40), (184, 22), (215, 14), (245, 30), (276, 24),
            ],
            band: 0.1 ... 0.8,
            seed: 5.3
        )
        static let writeCurve = Curve(
            frame: [
                (0, 52), (31, 50), (61, 47), (92, 51), (123, 45), (153, 50), (184, 48), (215, 44), (245, 49), (276, 47),
            ],
            band: 0.05 ... 0.4,
            seed: 6.6
        )
        static let batteryCurve = Curve(
            frame: [(0, 6), (69, 8), (138, 9.6), (207, 11), (276, 12.3)],
            band: 0.6 ... 0.95,
            seed: 0.9
        )
    }
#endif
