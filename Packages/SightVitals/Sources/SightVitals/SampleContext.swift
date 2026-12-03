// SPDX-License-Identifier: Apache-2.0

import Foundation

/// What the sampler tells a source about one read: when it began, and how it follows the source's previous read.
///
/// A source that turns a counter into a rate divides the counter's change by `continuousElapsed`. When that is `nil`
/// (the first read, or something came between the two reads) the rate is `.unknown(.notReported)`: never an average
/// across a hole, and never a zero.
public struct SampleContext: Sendable, Codable, Equatable {
    /// When this read began, on the Mac's clock. The sample is stamped with this date.
    public let time: Date

    /// The time since the source's previous successful read began, on the sampler's monotonic clock, or `nil` when
    /// the source has had no successful read since the sampler started.
    public let sincePrevious: Duration?

    /// Whether nothing came between the previous successful read and this one: no missed or failed slot, no late
    /// wakeup, no time when the source was not read or was unavailable, no restart. False when there is no previous
    /// read.
    public let isContinuous: Bool

    /// Makes a context. It is continuous only when there is a previous read.
    public init(time: Date, sincePrevious: Duration?, isContinuous: Bool) {
        self.time = time
        self.sincePrevious = sincePrevious
        self.isContinuous = isContinuous && sincePrevious != nil
    }

    /// The time to divide a counter's change by: the time since the previous read when nothing came between,
    /// otherwise `nil`.
    public var continuousElapsed: Duration? {
        isContinuous ? sincePrevious : nil
    }
}
