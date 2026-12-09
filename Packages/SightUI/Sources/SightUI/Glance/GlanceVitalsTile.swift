// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// One tile of the Glance vitals strip (A3): a label, the value now and a sparkline of the last minute.
public struct GlanceVitalsTile: Sendable, Hashable, Identifiable {
    /// Which vital a tile shows. It sets the label.
    public enum Kind: Sendable, Hashable, CaseIterable {
        case cpu
        case memory
        case network
        case battery
        /// In place of the battery on a Mac that has none.
        case disk

        /// The label drawn on the tile and read first by VoiceOver.
        public var label: String {
            switch self {
            case .cpu: VitalsText.cpu
            case .memory: VitalsText.memory
            case .network: VitalsText.network
            case .battery: VitalsText.battery
            case .disk: VitalsText.disk
            }
        }
    }

    /// What a tile draws.
    public enum Content: Sendable, Hashable {
        /// One value and its sparkline.
        case single(VitalMetric)
        /// Received over sent, each with its line; sent is the dashed one. Both rates share one scale.
        case receivedAndSent(received: VitalMetric, sent: VitalMetric)

        /// The metrics, in the order they are drawn.
        var metrics: [VitalMetric] {
            switch self {
            case let .single(metric): [metric]
            case let .receivedAndSent(received, sent): [received, sent]
            }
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
        let metrics = content.metrics
        let unit = metrics.first?.unit ?? .fraction
        return SparklineScale.shared(by: metrics.map(\.series), unit: unit, in: window)
    }

    /// What the tile shows and says now, one readout per metric, in drawing order.
    public func readouts(in window: DateInterval, formatter: SightFormatter) -> [VitalReadout] {
        let scale = scale(in: window)
        return content.metrics.map { VitalReadout(metric: $0, window: window, scale: scale, formatter: formatter) }
    }

    /// What VoiceOver reads: the label, then the value with its trend.
    ///
    /// "CPU", "23%, steady". The network tile reads both rates: "Received, 4.2 megabytes per second, rising. Sent,
    /// 310 kilobytes per second, steady." When both are in the same state without a value, it says that once.
    public func accessibility(in window: DateInterval, formatter: SightFormatter) -> (label: String, value: String) {
        let readouts = readouts(in: window, formatter: formatter)
        switch content {
        case .single:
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
