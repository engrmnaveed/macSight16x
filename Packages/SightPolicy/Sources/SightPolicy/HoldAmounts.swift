// SPDX-License-Identifier: Apache-2.0

import SightCore

/// What is known of the bytes of a hold's flows, added up, so that the person is not told of one small flow and lets
/// many go with it (policy-engine §6).
public struct HoldAmounts: Sendable, Hashable {
    /// What the flows that wait tried to send, all together, as far as that is known, or `nil` if it is known of none.
    public let attempted: UInt64?

    /// Whether what one of them would send is not known, as it never is of a flow held at its start.
    public let hasNotKnown: Bool

    /// What had already left on all the flows that joined the hold, those that closed since included, when each was
    /// held.
    public let alreadySent: UInt64

    /// Whether every flow that joined the hold was held before any of its data left. Only then may anything say so.
    public var isBeforeAnyData: Bool {
        alreadySent == 0
    }

    init(attempted: UInt64?, hasNotKnown: Bool, alreadySent: UInt64) {
        self.attempted = attempted
        self.hasNotKnown = hasNotKnown
        self.alreadySent = alreadySent
    }

    /// Reads the amounts of a hold's flows.
    init(_ waiting: WaitingHold) {
        let attempted = waiting.flows.map(\.amount.attempted)
        let known = attempted.compactMap(\.self)
        self.init(
            attempted: known.isEmpty ? nil : known.reduce(0, Self.sum),
            hasNotKnown: known.count < attempted.count,
            alreadySent: waiting.alreadySent
        )
    }

    /// The two together, or the most there can be.
    static func sum(_ bytes: UInt64, _ more: UInt64) -> UInt64 {
        let sum = bytes.addingReportingOverflow(more)
        return sum.overflow ? .max : sum.partialValue
    }
}
