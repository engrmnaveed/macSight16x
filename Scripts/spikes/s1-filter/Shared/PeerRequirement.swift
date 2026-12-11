// SPDX-License-Identifier: Apache-2.0

import Foundation

/// Which end of the spike's XPC connection is asking.
enum PeerRole: Sendable {
    /// The host app, which connects to the filter.
    case host
    /// The filter, which listens for the host.
    case filter
}

/// The code-signing requirement each end of the XPC connection holds the other to (ruling L6).
///
/// It is made from fixed text and two values this process reads from its own signature: its team and its signing
/// identifier. Nothing of the peer goes into it, so a peer cannot shape the check it is held to. The peer's
/// identifier is this process's own with `.filter` added (the host) or taken off (the filter): the same team, the
/// other half of the pair. An unsigned or ad hoc build has no team, so it gets no requirement, and the spike then
/// neither listens nor connects.
enum PeerRequirement {
    /// The part the filter's identifier has beyond the host's.
    static let filterSuffix = ".filter"

    /// The requirement for the peer of `role`, or `nil` when either value is not of the expected form. The values are
    /// checked so that the text is always well formed: `setCodeSigningRequirement` throws on malformed text.
    static func text(forPeerOf role: PeerRole, ownTeam: String?, ownIdentifier: String?) -> String? {
        guard let ownTeam, isTeam(ownTeam), let ownIdentifier, isIdentifier(ownIdentifier) else {
            return nil
        }
        let peer: String
        switch role {
        case .host:
            peer = ownIdentifier + filterSuffix
        case .filter:
            guard ownIdentifier.hasSuffix(filterSuffix) else {
                return nil
            }
            peer = String(ownIdentifier.dropLast(filterSuffix.utf8.count))
        }
        guard isIdentifier(peer) else {
            return nil
        }
        return "anchor apple generic and identifier \"\(peer)\" and certificate leaf[subject.OU] = \"\(ownTeam)\""
    }

    /// The Mach service name the filter listens on: the group, which is the team and the host's identifier, and
    /// `.filter`. `nil` when a value is not of the expected form.
    static func serviceName(ownTeam: String?, hostIdentifier: String?) -> String? {
        guard let ownTeam, isTeam(ownTeam), let hostIdentifier, isIdentifier(hostIdentifier) else {
            return nil
        }
        return ownTeam + "." + hostIdentifier + filterSuffix
    }

    /// Ten capital letters and digits.
    static func isTeam(_ text: String) -> Bool {
        text.utf8.count == 10 && text.utf8.allSatisfy { isUpper($0) || isDigit($0) }
    }

    /// A reverse-DNS bundle identifier of letters, digits, hyphens and single dots, 3 to 155 bytes long, that does
    /// not start or end with a dot.
    static func isIdentifier(_ text: String) -> Bool {
        let bytes = Array(text.utf8)
        guard (3 ... 155).contains(bytes.count), bytes.first != UInt8(ascii: "."), bytes.last != UInt8(ascii: ".")
        else {
            return false
        }
        var previousDot = false
        for byte in bytes {
            let dot = byte == UInt8(ascii: ".")
            guard dot || isUpper(byte) || isLower(byte) || isDigit(byte) || byte == UInt8(ascii: "-"),
                  !(dot && previousDot)
            else {
                return false
            }
            previousDot = dot
        }
        return bytes.contains(UInt8(ascii: "."))
    }

    private static func isUpper(_ byte: UInt8) -> Bool {
        byte >= UInt8(ascii: "A") && byte <= UInt8(ascii: "Z")
    }

    private static func isLower(_ byte: UInt8) -> Bool {
        byte >= UInt8(ascii: "a") && byte <= UInt8(ascii: "z")
    }

    private static func isDigit(_ byte: UInt8) -> Bool {
        byte >= UInt8(ascii: "0") && byte <= UInt8(ascii: "9")
    }
}
