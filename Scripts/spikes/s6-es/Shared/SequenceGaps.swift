// SPDX-License-Identifier: Apache-2.0

/// Counts the events the system could not deliver, from a message sequence number (`ESMessage.h`, `seq_num` per kind
/// and `global_seq_num` per client): with nothing lost, each number is the one before it plus one, and a jump forward
/// is that many events lost.
///
/// A new client starts its numbers again. The client says so (`markNewStart`) before its first message, and the next
/// number is then a new baseline, never a loss. A number that is not ahead of the last, with no start marked, is
/// counted as `notAscending` and taken as a new baseline: it is never read as a loss of nearly 2^64 events. Numbers
/// wrap at 2^64, so the number after the largest is zero.
struct SequenceGapCounter: Sendable, Equatable {
    /// The largest forward jump read as a loss; anything further is a step back.
    static let largestGap = UInt64.max / 2

    private var last: UInt64 = 0
    private var hasBaseline = false
    /// Events lost, in all.
    private(set) var lost: UInt64 = 0
    /// Numbers that were not ahead of the last one, with no new start marked.
    private(set) var notAscending: UInt64 = 0
    /// New starts marked.
    private(set) var starts: UInt64 = 0

    /// A new client: the next number is a new baseline.
    mutating func markNewStart() {
        hasBaseline = false
        starts &+= 1
    }

    /// Reads one message's number and gives back how many events were lost just before it.
    @discardableResult
    mutating func observe(_ number: UInt64) -> UInt64 {
        defer {
            last = number
            hasBaseline = true
        }
        guard hasBaseline else {
            return 0
        }
        let gap = number &- (last &+ 1)
        if gap > Self.largestGap {
            notAscending &+= 1
            return 0
        }
        lost &+= gap
        return gap
    }
}
