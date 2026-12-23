// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Why a value of the policy model could not be made. It names the rule that failed and carries nothing of the text
/// or bytes it was given.
public enum ModelRefusal: Error, Sendable, Hashable, CaseIterable, PubliclyLoggable {
    // MARK: Domain names

    /// The name is empty.
    case nameEmpty
    /// The name is longer than 253 bytes.
    case nameTooLong
    /// The name ends with a dot. A typed name may; its one final dot is dropped before it is read.
    case nameEndsWithDot
    /// The name has a single label; a domain needs at least two.
    case nameHasOneLabel
    /// The name has more than `HostName.maximumListedLabels` labels. It is a host name, but nothing in a policy can
    /// name it: only a domain above it can.
    case nameHasTooManyLabels
    /// A label is empty: two dots in a row, or a dot at the start.
    case labelEmpty
    /// A label is longer than 63 bytes.
    case labelTooLong
    /// A label starts or ends with a hyphen.
    case labelHyphenAtEdge
    /// The last label starts with a digit, so the name could be read as an address.
    case lastLabelStartsWithDigit
    /// The name has a byte that is not ASCII. Names are held as A-labels (`xn--…`) only.
    case nameNotASCII
    /// The name has an ASCII byte other than a lower-case letter, a digit, a hyphen or a dot between labels: an
    /// upper-case letter where only the canonical form is read, a wildcard, a port, an underscore, a space.
    case nameByteNotAllowed

    // MARK: Keys and signatures

    /// A key is not 1 to 64 bytes of `a` to `z`, `0` to `9` and `-`: a category's, a service's, or an agent's.
    case keyNotAllowed
    /// A team identifier is not ten upper-case letters and digits.
    case teamNotAllowed
    /// A signing identifier is empty, longer than 255 bytes, or has a byte other than letters, digits, `.`, `-`
    /// and `_`.
    case signingIdentifierNotAllowed

    // MARK: Addresses and ports

    /// A prefix length is longer than the family's address: 32 bits for IPv4, 128 for IPv6.
    case prefixLengthTooLong
    /// A range's address has bits set past its prefix length.
    case hostBitsSet
    /// A port range's lowest port is above its highest.
    case portsOutOfOrder

    // MARK: Grants

    /// A grant does not expire after it was issued.
    case grantEndsBeforeItStarts
    /// A grant for this session names an actor and not a session.
    case sessionGrantWithoutSession
    /// A grant lasts longer than `Grant.longest`.
    case grantTooLong

    // MARK: Settings

    /// The score that gives Note or Hold is below 1 or above the highest score there can be.
    case thresholdOutOfRange
    /// The score that gives Note is above the score that gives Hold.
    case noteAboveHold
    /// A hold's timeout or its cap is zero.
    case holdTimeZero
    /// A hold's timeout is longer than its cap.
    case holdTimeoutAboveCap
}

extension ModelRefusal {
    /// The policy's refusal for the rule of `HostName`'s written form that a name broke.
    init(_ refusal: HostNameRefusal) {
        switch refusal {
        case .empty: self = .nameEmpty
        case .notASCII: self = .nameNotASCII
        case .tooLong: self = .nameTooLong
        case .endsWithDot: self = .nameEndsWithDot
        case .labelEmpty: self = .labelEmpty
        case .labelTooLong: self = .labelTooLong
        case .byteNotAllowed: self = .nameByteNotAllowed
        case .labelHyphenAtEdge: self = .labelHyphenAtEdge
        case .oneLabel: self = .nameHasOneLabel
        case .lastLabelStartsWithDigit: self = .lastLabelStartsWithDigit
        }
    }
}
