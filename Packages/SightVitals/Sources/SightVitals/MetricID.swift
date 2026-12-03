// SPDX-License-Identifier: Apache-2.0

/// Names one metric: what is measured and, where there are several, which one.
public struct MetricID: Sendable, Codable, Hashable {
    /// What is measured.
    public let name: MetricName

    /// Which one, or `nil` when there is only one, such as total CPU usage.
    public let instance: MetricInstance?

    /// Names a metric.
    public init(_ name: MetricName, instance: MetricInstance? = nil) {
        self.name = name
        self.instance = instance
    }
}
