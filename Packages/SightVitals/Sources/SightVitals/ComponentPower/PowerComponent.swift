// SPDX-License-Identifier: Apache-2.0

/// A part of the Mac whose power is read, and the one table that says which channels count its energy.
///
/// The channels' names are not documented. The table holds only those spike S2 saw and docs/decisions.md #42 D allows,
/// and any other channel is asked for nothing but its name. The GPU is not in it: two channels carry its name, and they
/// disagreed (docs/engineering/spikes/S2-sensors.md §4.4).
enum PowerComponent: Sendable, CaseIterable {
    case cpu
    case neural
    case memory

    /// The group the channels are in, the only one that is listed.
    static let group = "Energy Model"

    /// The part whose energy a channel of this name counts, or `nil` when the table does not have the name.
    init?(channelNamed name: String) {
        if name == "CPU Energy" {
            self = .cpu
        } else if Self.isNumbered(name, after: "ANE") {
            self = .neural
        } else if Self.isNumbered(name, after: "DRAM") {
            self = .memory
        } else {
            return nil
        }
    }

    var metric: MetricName {
        switch self {
        case .cpu: ComponentPowerMetric.cpu
        case .neural: ComponentPowerMetric.neural
        case .memory: ComponentPowerMetric.memory
        }
    }

    /// Whether this part can stand still. The Neural Engine is off while nothing uses it. The processor is running
    /// whenever it is asked, and memory uses power to keep what is in it. So a zero from either is no figure: its
    /// counter has not moved.
    var canBeOff: Bool {
        self == .neural
    }

    /// The most this part is believed to use, in watts. A figure above it is not one, and is dropped, never cut to fit.
    /// The bounds are the project's own, from general knowledge and not from Apple
    /// (docs/engineering/vitals/component-power.md §3).
    var most: Double {
        switch self {
        // About what the whole of the largest Mac with Apple silicon draws.
        case .cpu: 300
        case .neural, .memory: 100
        }
    }

    /// Whether this part can use this much power, in watts.
    func canUse(_ watts: Double) -> Bool {
        (0 ... most).contains(watts) && (watts > 0 || canBeOff)
    }

    /// Whether a name is this text followed by a number of one or two digits and nothing else.
    private static func isNumbered(_ name: String, after text: String) -> Bool {
        guard name.hasPrefix(text) else { return false }
        let number = name.dropFirst(text.count).utf8
        return (1 ... 2).contains(number.count) && number.allSatisfy { (48 ... 57).contains($0) }
    }
}
