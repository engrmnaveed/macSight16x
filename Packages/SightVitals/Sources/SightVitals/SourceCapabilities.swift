// SPDX-License-Identifier: Apache-2.0

import SightCore

/// What one source can tell on this Mac now, as data, and how often it asks to be read.
///
/// Screens read this to decide which tiles to show, so a tile for a metric the source cannot know is left out
/// rather than shown empty or as zero.
public struct SourceCapabilities: Sendable, Equatable {
    /// Why the source cannot read anything, or `nil` when it can.
    public let unavailableReason: SourceUnavailableReason?

    /// How well the source knows each metric it produces. A name it leaves out is `Coverage.unavailable`.
    public let coverage: [MetricName: Coverage]

    /// How often the source asks to be read.
    public let rule: SamplingRule

    /// Describes a source that can read: its coverage of each metric name, and the rule it asks for.
    public init(coverage: [MetricName: Coverage], rule: SamplingRule = .standard) {
        unavailableReason = nil
        self.coverage = coverage
        self.rule = rule
    }

    private init(unavailableReason: SourceUnavailableReason) {
        self.unavailableReason = unavailableReason
        coverage = [:]
        rule = .standard
    }

    /// Describes a source that cannot read anything on this Mac, and why. It covers no metric.
    public static func unavailable(_ reason: SourceUnavailableReason) -> SourceCapabilities {
        SourceCapabilities(unavailableReason: reason)
    }

    /// Whether the source can read on this Mac.
    public var isAvailable: Bool {
        unavailableReason == nil
    }

    /// How well the source knows one metric. `Coverage.unavailable` for a name it does not list, and for every name
    /// when the source is unavailable.
    public func coverage(of name: MetricName) -> Coverage {
        guard isAvailable else { return .unavailable }
        return coverage[name] ?? .unavailable
    }
}

public extension SourceCapabilities {
    /// The metrics where readings claim more, or something other, than this table allows.
    ///
    /// A reading contradicts the table when it has a value for a metric the source cannot know, or says
    /// `notCovered` for a metric the source covers. Empty means the readings are as honest as the table.
    func contradictions(in readings: MetricReadings) -> Set<MetricName> {
        var found: Set<MetricName> = []
        for (metric, reading) in readings where !allows(reading, for: metric.name) {
            found.insert(metric.name)
        }
        return found
    }

    /// Whether one reading of a metric agrees with this table: a value only for a metric the source covers, and
    /// `notCovered` only for one it does not. The sampler leaves out a reading that does not agree.
    func allows(_ reading: Observed<Double>, for name: MetricName) -> Bool {
        coverage(of: name).allows(reading)
    }
}

extension SourceCapabilities: Codable {
    private enum CodingKeys: String, CodingKey {
        case unavailableReason
        case coverage
        case rule
    }

    /// Decodes a report. An unavailable source decodes with no coverage, whatever the data says.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let reason = try container.decodeIfPresent(SourceUnavailableReason.self, forKey: .unavailableReason) {
            self.init(unavailableReason: reason)
        } else {
            let coverage = try container.decode([String: Coverage].self, forKey: .coverage)
            try self.init(
                coverage: Dictionary(uniqueKeysWithValues: coverage.map { (MetricName(decoded: $0.key), $0.value) }),
                rule: container.decode(SamplingRule.self, forKey: .rule)
            )
        }
    }

    /// Encodes the reason, the coverage as an object keyed by metric name, and the rule.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(unavailableReason, forKey: .unavailableReason)
        let byText = Dictionary(uniqueKeysWithValues: coverage.map { ($0.key.text, $0.value) })
        try container.encode(byText, forKey: .coverage)
        try container.encode(rule, forKey: .rule)
    }
}
