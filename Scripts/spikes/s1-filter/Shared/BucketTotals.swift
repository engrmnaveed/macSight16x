// SPDX-License-Identifier: Apache-2.0

// Moved unchanged from FilterState.swift (piece E2), so that the state's file stays within the lint's length.

/// Which of the four data callbacks was called.
enum DataCallback: Sendable, Equatable, CaseIterable {
    case inbound, outbound, inboundComplete, outboundComplete
}

/// A count per bucket, held inline so that the hot path adds to it without allocating, and one more for the flows whose
/// bucket was not known at flow time.
struct BucketTotals: Sendable {
    /// One slot per bucket, and the last for `nil`. A test holds `PathBucket` to fewer cases than this.
    static let slots = 16

    private var counts = InlineArray<16, UInt64>(repeating: 0)

    /// The slot of a bucket: its place in `PathBucket.allCases`, found without building that array (which allocates);
    /// the last slot for `nil`. A test holds the two to the same order.
    static func slot(_ bucket: PathBucket?) -> Int { // swiftlint:disable:this cyclomatic_complexity
        switch bucket {
        case .safari?: 0
        case .webKit?: 1
        case .firefox?: 2
        case .chrome?: 3
        case .mDNSResponder?: 4
        case .mDNSResponderHelper?: 5
        case .curl?: 6
        case .networkQuality?: 7
        case .git?: 8
        case .otherApple?: 9
        case .other?: 10
        case .notIdentified?: 11
        case .noToken?: 12
        case nil: slots - 1
        }
    }

    /// Adds to the count of a bucket, or of the flows whose bucket was not known at flow time (`nil`).
    mutating func add(_ bucket: PathBucket?, _ amount: UInt64) {
        counts[Self.slot(bucket)] &+= amount
    }

    /// The count of a bucket, or of the flows whose bucket was not known at flow time (`nil`).
    func total(_ bucket: PathBucket?) -> UInt64 {
        counts[Self.slot(bucket)]
    }

    /// One count per bucket, in the order of `PathBucket.allCases`, then the count of the flows whose bucket was not
    /// known at flow time. Allocates; never called in the hot path.
    var record: [UInt64] {
        PathBucket.allCases.map { total($0) } + [total(nil)]
    }
}
