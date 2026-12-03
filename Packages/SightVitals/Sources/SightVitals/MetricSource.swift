// SPDX-License-Identifier: Apache-2.0

import SightCore

/// What one read of a source returned: a reading for each metric it read.
///
/// A reading the source did not get this time is `.unknown(.notReported)`, never a zero or a default. A metric the
/// source cannot know on this Mac is left out.
public typealias MetricReadings = [MetricID: Observed<Double>]

/// A source of vitals: CPU, memory, network, disk, power, or one kind of sensor.
///
/// The sampler asks each source what it can tell, then reads it on its schedule (docs/engineering/architecture.md §6).
/// An actor, a class or a plain value can conform. `sample()` is never called twice at once for the same source.
public protocol MetricSource: Sendable {
    /// Names this source. Unique among the sources one sampler reads, and the same for the source's lifetime.
    var id: MetricSourceID { get }

    /// What this source can tell on this Mac now, and how often it asks to be read.
    func capabilities() async -> SourceCapabilities

    /// Reads every metric the source covers, once.
    func sample() async throws(SampleFailure) -> MetricReadings
}
