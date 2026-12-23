// SPDX-License-Identifier: Apache-2.0

import SightCore

/// What is known of the bytes of all the flows that wait on one hold, so that the person is not told of a small first
/// flow and lets a large one go with it (policy-engine §6).
public struct HoldAmounts: Sendable, Hashable {
    /// The most that any one of them tried to send, or `nil` if that is known of none.
    public let largestAttempted: UInt64?

    /// The most that had already left on any one of them when it was held.
    public let mostAlreadySent: UInt64

    /// Whether what one of them would send is not known, as it never is of a flow held at its start.
    public let hasNotKnown: Bool

    /// Whether every flow that joined the hold was held before any of its data left, those that closed since included.
    /// Only then may anything say so.
    public let isBeforeAnyData: Bool

    init(largestAttempted: UInt64?, mostAlreadySent: UInt64, hasNotKnown: Bool, isBeforeAnyData: Bool) {
        self.largestAttempted = largestAttempted
        self.mostAlreadySent = mostAlreadySent
        self.hasNotKnown = hasNotKnown
        self.isBeforeAnyData = isBeforeAnyData
    }

    /// Reads the amounts of a hold's flows.
    init(_ waiting: WaitingHold) {
        let amounts = waiting.flows.map(\.amount)
        self.init(
            largestAttempted: amounts.compactMap(\.attempted).max(),
            mostAlreadySent: amounts.map(\.alreadySent).max() ?? 0,
            hasNotKnown: amounts.contains { $0.attempted == nil },
            isBeforeAnyData: waiting.isBeforeAnyData
        )
    }
}

private extension HoldAmount {
    /// What the flow tried to send, or `nil` if that is not known.
    var attempted: UInt64? {
        guard case let .midFlow(_, .known(attempted)) = self else { return nil }
        return attempted
    }

    /// What had left when it was held.
    var alreadySent: UInt64 {
        guard case let .midFlow(alreadySent, _) = self else { return 0 }
        return alreadySent
    }
}
