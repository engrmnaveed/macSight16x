// SPDX-License-Identifier: Apache-2.0

/// What a source can tell that is not a number changing over time: its hardware, and its lists of volumes, drives
/// and interfaces (docs/engineering/architecture.md §6.4).
///
/// Facts hold observed text, such as a volume's or an interface's name, and addresses. They stay in memory, print
/// redacted, and never become part of a metric name, the rings or the metrics store. `Codable` is for demo mode's
/// fixtures only: nothing in the app writes facts to disk. A value that changes every second is not a fact: the
/// boot time is, and whoever shows the uptime works it out.
public protocol VitalsFacts: Sendable, Codable, Equatable {
    /// The source whose facts these are. Each source has one facts type.
    static var source: MetricSourceID { get }
}
