// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightNet

/// What a reader gets for one stored gap: a span in which a source was not observing one of its streams, and why, where
/// this version knows the reason.
///
/// Something may have been missed inside it, whatever the reason, so a count over it is the least there was. A gap
/// whose reason is not known is no exception: nothing says that it missed nothing.
public struct FlowGapRecord: Sendable, Hashable {
    /// The provider.
    public let source: ConnectionProviderID

    /// The stream.
    public let stream: FlowStream

    /// When the provider stopped observing, in store time.
    public let from: Date

    /// When it was observing again, in store time.
    public let to: Date

    /// Why it could not observe. Not known where the store holds a reason this version does not have, as one a later
    /// version wrote.
    public let reason: Observed<GapReason>

    /// Makes a record, or refuses times that are not finite numbers or that run backward.
    public init(
        source: ConnectionProviderID,
        stream: FlowStream,
        from: Date,
        to: Date,
        reason: Observed<GapReason>
    ) throws(FlowValueRefusal) {
        try FlowTime.check(from, to)
        guard from <= to else { throw .gapEndsBeforeItStarts }
        self.source = source
        self.stream = stream
        self.from = from
        self.to = to
        self.reason = reason
    }

    /// The record of a gap as it was handed to the store.
    public init(_ gap: FlowGap) {
        source = gap.source
        stream = gap.stream
        from = gap.gap.from
        to = gap.gap.to
        reason = .known(gap.gap.reason)
    }
}
