// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Why a stored fact has no value, as the store keeps it: the reason column beside each fact that may be missing.
///
/// The first two are `UnknownReason`'s, the provider's own. The third is Sight's: it had the fact and chose not to
/// store it, as for a browser's far end (the owner's ruling on M2-07, "live only"), so the reason is not the
/// provider's and `Observed` has no case for it.
public enum UnknownCode: Int64, Sendable, Hashable, CaseIterable {
    /// The provider cannot know this kind of fact (`UnknownReason.notCovered`).
    case notCovered = 1
    /// The provider knows this kind of fact but did not get it for this record (`UnknownReason.notReported`).
    case notReported = 2
    /// Sight had the fact and chose not to store it.
    case notKept = 3

    /// The code of a provider's reason.
    public init(_ reason: UnknownReason) {
        switch reason {
        case .notCovered: self = .notCovered
        case .notReported: self = .notReported
        }
    }

    /// Reads a stored code, or refuses one no case has.
    public init(code: Int64) throws(FlowValueRefusal) {
        guard let known = UnknownCode(rawValue: code) else { throw .unknownCode }
        self = known
    }

    /// The code as the store keeps it.
    public var code: Int64 {
        rawValue
    }

    /// The provider's reason, or `nil` for `notKept`, which is Sight's and no provider's.
    public var reason: UnknownReason? {
        switch self {
        case .notCovered: .notCovered
        case .notReported: .notReported
        case .notKept: nil
        }
    }
}
