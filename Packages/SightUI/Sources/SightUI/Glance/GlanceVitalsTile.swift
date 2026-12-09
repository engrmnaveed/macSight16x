// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// One tile of the Glance vitals strip (A3): a label, the value now and a sparkline of the last minute.
public struct GlanceVitalsTile: Sendable, Codable, Hashable, Identifiable {
    /// Which vital a tile shows. It sets the label.
    public enum Kind: String, Sendable, Codable, Hashable, CaseIterable {
        case cpu
        case memory
        case network
        case battery
        /// Free disk space, in place of the battery on a Mac that has none. No frame draws it yet: it follows the
        /// pattern of the other tiles and waits for design's eye.
        case disk

        /// The label drawn on the tile and read first by VoiceOver.
        public var label: String {
            switch self {
            case .cpu: VitalsText.cpu
            case .memory: VitalsText.memory
            case .network: VitalsText.network
            case .battery: VitalsText.battery
            case .disk: VitalsText.diskFree
            }
        }
    }

    /// What a tile draws.
    public enum Content: Sendable, Codable, Hashable {
        /// One value and its sparkline.
        case single(VitalMetric)
        /// Received over sent, each with its line; sent is the dashed one. Both rates share one scale.
        case receivedAndSent(received: VitalMetric, sent: VitalMetric)
        /// A value, and a sparkline of another metric that says the same thing on a fixed scale: free disk space
        /// in bytes, drawn as the free share of the disk. The trend is the line's.
        case valueWithLine(value: VitalMetric, line: VitalMetric)

        /// The metrics whose values are shown, in the order they are drawn.
        var shownMetrics: [VitalMetric] {
            switch self {
            case let .single(metric): [metric]
            case let .receivedAndSent(received, sent): [received, sent]
            case let .valueWithLine(value, _): [value]
            }
        }

        /// The metrics the sparkline draws, first solid, then dashed.
        var drawnMetrics: [VitalMetric] {
            switch self {
            case let .single(metric): [metric]
            case let .receivedAndSent(received, sent): [received, sent]
            case let .valueWithLine(_, line): [line]
            }
        }

        /// The metric whose line gives a shown metric's trend, when it is another one.
        var trendLine: VitalMetric? {
            if case let .valueWithLine(_, line) = self {
                return line
            }
            return nil
        }
    }

    /// Which vital this is.
    public let kind: Kind

    /// What it draws.
    public let content: Content

    /// Makes a tile.
    public init(kind: Kind, content: Content) {
        self.kind = kind
        self.content = content
    }

    /// The kind: a strip shows each vital once.
    public var id: Kind {
        kind
    }

    /// The scale the tile's sparklines share in a window.
    public func scale(in window: DateInterval) -> SparklineScale {
        let metrics = content.drawnMetrics
        let unit = metrics.first?.unit ?? .fraction
        return SparklineScale.shared(by: metrics.map(\.series), unit: unit, in: window)
    }

    /// What the tile shows and says now, one readout per shown metric, in drawing order. Rates take the compact
    /// form for tiles.
    public func readouts(in window: DateInterval, formatter: SightFormatter) -> [VitalReadout] {
        let scale = scale(in: window)
        return content.shownMetrics.map {
            VitalReadout(
                metric: $0,
                window: window,
                scale: scale,
                formatter: formatter,
                compactRates: true,
                line: content.trendLine
            )
        }
    }

    /// Whether the sparkline has anything to draw: some drawn metric's source can read.
    var drawsLine: Bool {
        content.drawnMetrics.contains { $0.availability == .available }
    }

    /// The tile's help tag: why there is no value, when a metric gives a cause.
    public func help(in window: DateInterval, formatter: SightFormatter) -> String? {
        let helps = readouts(in: window, formatter: formatter).compactMap(\.help)
        return helps.isEmpty ? nil : Array(Set(helps)).sorted().joined(separator: " ")
    }

    /// What VoiceOver reads: the label, then the value with its trend.
    ///
    /// "CPU", "23%, steady". The network tile reads both rates: "Received, 4.2 megabytes per second, rising. Sent,
    /// 310 kilobytes per second, steady." When both are in the same state without a value, it says that once.
    public func accessibility(in window: DateInterval, formatter: SightFormatter) -> (label: String, value: String) {
        let readouts = readouts(in: window, formatter: formatter)
        switch content {
        case .single, .valueWithLine:
            return (kind.label, readouts.first?.spokenWithTrend ?? "")
        case .receivedAndSent:
            guard readouts.count == 2 else { return (kind.label, "") }
            let (received, sent) = (readouts[0], readouts[1])
            if received.trend == nil, sent.trend == nil, received.spoken == sent.spoken {
                return (kind.label, received.spoken)
            }
            let value = VitalsText.sentences([
                VitalsText.listing([VitalsText.received, received.spokenWithTrend]),
                VitalsText.listing([VitalsText.sent, sent.spokenWithTrend]),
            ])
            return (kind.label, value)
        }
    }
}
