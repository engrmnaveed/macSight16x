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
/// An actor, a class or a plain value can conform. `sample(context:)` is never called twice at once for the same
/// source. A read that can block for more than a few milliseconds does that work off the shared cooperative pool.
public protocol MetricSource: Sendable {
    /// Names this source. Unique among the sources one sampler reads, and the same for the source's lifetime.
    var id: MetricSourceID { get }

    /// Gives the source a way to ask things of the sampler that reads it, such as to be asked for its capabilities
    /// again. Called at the start of every run, before the source is asked what it can tell, each time with a new
    /// value; the one from the run before no longer does anything. A source that asks for nothing ignores it, which
    /// is the default. A source that keeps it declares its method `async`, as here: called on the source's own type,
    /// a method that is not `async` would lose to the default, which is.
    func connect(_ requests: SourceRequests) async

    /// What this source can tell on this Mac now, and how often it asks to be read.
    func capabilities() async -> SourceCapabilities

    /// Reads every metric the source covers, once. The context says when the read began and how it follows the
    /// previous one, so a source can turn counters into rates without a clock of its own.
    func sample(context: SampleContext) async throws(SampleFailure) -> MetricReadings

    /// The source's facts, read now, or `nil` when it has none, which is the default. The sampler reads them after
    /// each answer that says the source is available, and when the source says they changed; it keeps them, so a
    /// screen never reads the system for them (docs/engineering/architecture.md §6.4). A read that can block goes
    /// through `OffPoolReader`. A source that has facts declares this exact signature: one that returns its own
    /// type instead does not meet the requirement, and the default is used.
    func readFacts() async throws(SampleFailure) -> (any VitalsFacts)?
}

public extension MetricSource {
    /// Keeps nothing: this source asks nothing of its sampler.
    func connect(_: SourceRequests) async {}

    /// Has none.
    func readFacts() async throws(SampleFailure) -> (any VitalsFacts)? {
        nil
    }
}
