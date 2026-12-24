// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet

/// Which of a provider's two streams a gap is on.
public enum FlowStream: Sendable, Hashable, CaseIterable, FlowCoded {
    /// The connection stream.
    case connections
    /// The process stream.
    case processes

    /// 0 connections, 1 processes.
    public var code: Int64 {
        switch self {
        case .connections: 0
        case .processes: 1
        }
    }
}

/// A span in which a source was not observing one of its streams, as the store keeps it: the provider's own gaps as
/// it sent them, and those only the store can know (`notRunning` and `notLooking` at a start, and a resync's
/// `subscriberFellBehind`). Stored and read as "not observed", never as silence.
public struct FlowGap: Sendable, Hashable {
    /// The provider.
    public let source: ConnectionProviderID

    /// The stream.
    public let stream: FlowStream

    /// The span and its reason, in store time.
    public let gap: ObservationGap

    /// Makes a stored gap, or refuses one whose times are not finite numbers.
    public init(source: ConnectionProviderID, stream: FlowStream, gap: ObservationGap) throws(FlowValueRefusal) {
        try FlowTime.check(gap.from, gap.to)
        self.source = source
        self.stream = stream
        self.gap = gap
    }
}
