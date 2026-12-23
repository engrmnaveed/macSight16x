// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// The Sensors panel (B16): temperatures by part, the fans, and from 4× the power of the parts that are neither.
///
/// Every figure comes from an interface macOS does not document, so each can stop after an update. What cannot be read
/// is left out: a part whose metric is unavailable has no row, and a panel with nothing left is not drawn. That is
/// unlike the panels of documented sources, which stay and say "Unavailable".
///
/// The frame names the processor's temperature. No source can give it: where the numbered sensors sit is not known. So
/// the value is the hottest sensor's, and the numbered ones are "Other sensors".
public struct SystemSensorsPanel: Sendable, Codable, Hashable {
    /// The hottest of every sensor read (`temperature.hottest`): the value, and a neutral line.
    public let hottest: SystemMetricLine

    /// The SSD's temperature (`temperature.ssd`).
    public let ssd: VitalMetric

    /// The battery's temperature (`temperature.battery`).
    public let battery: VitalMetric

    /// The hottest of the sensors macOS numbers without saying where they sit (`temperature.sensors.hottest`).
    public let otherSensors: VitalMetric

    /// The fans: the second line, and from 4× a row for each.
    public let fans: SystemFans

    /// The power of the parts of the chip, from 4×; `nil` while it is not read.
    public let power: SystemPartPower?

    /// Makes the panel.
    public init(
        hottest: SystemMetricLine,
        ssd: VitalMetric,
        battery: VitalMetric,
        otherSensors: VitalMetric,
        fans: SystemFans,
        power: SystemPartPower?
    ) {
        self.hottest = hottest
        self.ssd = ssd
        self.battery = battery
        self.otherSensors = otherSensors
        self.fans = fans
        self.power = power
    }

    /// Whether a temperature can be read, or has not been said yet.
    var hasTemperatures: Bool {
        [hottest.now, ssd, battery, otherSensors].contains { !$0.isUnavailable }
    }

    /// Whether the panel has something to draw: a temperature or a fan's speed. Power alone does not keep it.
    var isDrawn: Bool {
        hasTemperatures || !fans.readable.isEmpty
    }
}

/// What a source says of a Mac's fans.
public enum SystemFans: Sendable, Codable, Hashable {
    /// The source has not answered yet: nothing is said.
    case notReadYet
    /// This Mac has no fans: nothing is said, and never "off".
    case noFans
    /// Whether there are fans, or how fast they turn, cannot be read on this Mac.
    case notReported
    /// Each fan's speed (`fans.speed`), in the order the Mac numbers them.
    case speeds([VitalMetric])

    /// The fans whose speed can be read, each with its number, counted from 1.
    var readable: [(number: Int, speed: VitalMetric)] {
        guard case let .speeds(speeds) = self else { return [] }
        return speeds.enumerated().filter { !$0.element.isUnavailable }.map { ($0.offset + 1, $0.element) }
    }
}

/// The power of three parts of the chip, each an average, since one reading can be a quarter off under a steady load
/// (docs/engineering/vitals/component-power.md).
public struct SystemPartPower: Sendable, Codable, Hashable {
    /// How long each figure is an average over so far, in seconds: never longer than any of them was read for. The rows
    /// say it.
    public let averagedOver: TimeInterval

    /// The longest `averagedOver` gets. The rows keep the room its words take from the start.
    public let averagedOverAtMost: TimeInterval

    /// The processor's (`component.power.cpu`).
    public let processor: VitalMetric

    /// The memory's (`component.power.memory`).
    public let memory: VitalMetric

    /// The Neural Engine's (`component.power.neural`).
    public let neuralEngine: VitalMetric

    /// Makes the three figures.
    public init(
        averagedOver: TimeInterval,
        atMost longest: TimeInterval,
        processor: VitalMetric,
        memory: VitalMetric,
        neuralEngine: VitalMetric
    ) {
        self.averagedOver = averagedOver
        averagedOverAtMost = longest
        self.processor = processor
        self.memory = memory
        self.neuralEngine = neuralEngine
    }
}
