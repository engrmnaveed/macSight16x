// SPDX-License-Identifier: Apache-2.0

// Comparing observed text with fixed constants. Every byte string the system hands the client (a path, a signing
// identifier, a team, a permission's service, a subject) is untrusted. The classifiers take it as a `Span`, which a
// function can read but never keep: the compiler refuses to let a span outlive the call. They compare it, byte for
// byte, with constants, and answer with a fixed case. Nothing here copies out, keeps, formats or logs an input.

/// Byte comparisons between an observed span and a constant.
enum ObservedBytes {
    /// Inputs longer than this are not read at all: no constant the spike compares with is anywhere near as long.
    static let longest = 4096

    /// Whether the observed bytes are exactly the constant.
    static func equals(_ observed: Span<CChar>, _ constant: [UInt8]) -> Bool {
        observed.count == constant.count && matches(observed, at: 0, constant)
    }

    /// Whether the constant stands in the observed bytes from `offset` on.
    static func matches(_ observed: Span<CChar>, at offset: Int, _ constant: [UInt8]) -> Bool {
        guard offset >= 0, offset <= observed.count, constant.count <= observed.count - offset else {
            return false
        }
        for index in constant.indices where UInt8(bitPattern: observed[offset + index]) != constant[index] {
            return false
        }
        return true
    }

    /// Whether the observed bytes are, from `offset` on, exactly the constant.
    static func ends(_ observed: Span<CChar>, at offset: Int, with constant: [UInt8]) -> Bool {
        offset >= 0 && observed.count - offset == constant.count && matches(observed, at: offset, constant)
    }

    /// Whether the observed bytes are, from `offset` on, exactly the constant with ASCII letters in either case. The
    /// constant's letters are in lower case; any other byte is compared as it is.
    static func endsFoldingCase(_ observed: Span<CChar>, at offset: Int, with lowercased: [UInt8]) -> Bool {
        guard offset >= 0, observed.count - offset == lowercased.count else {
            return false
        }
        for index in lowercased.indices {
            let byte = UInt8(bitPattern: observed[offset + index])
            if (isLetter(byte) ? byte | 0x20 : byte) != lowercased[index] {
                return false
            }
        }
        return true
    }

    /// Whether every byte in the range is an ASCII letter.
    static func allLetters(_ observed: Span<CChar>, upTo end: Int) -> Bool {
        guard end <= observed.count else {
            return false
        }
        for index in 0 ..< end where !isLetter(UInt8(bitPattern: observed[index])) {
            return false
        }
        return true
    }

    static func isLetter(_ byte: UInt8) -> Bool {
        (byte >= 0x41 && byte <= 0x5A) || (byte >= 0x61 && byte <= 0x7A)
    }

    static func isDigit(_ byte: UInt8) -> Bool {
        byte >= 0x30 && byte <= 0x39
    }
}

/// Our own identifiers, which the client reads from its own signature and its build at start. They are compared with
/// what is observed, to tell our own programs and subjects from others, and are never written to a report.
///
/// No identifier is written in the spike's source: the host's bundle identifier and the lab tool's signing identifier
/// come from the product's prefix constant through the build, and the team from the client's own signature. A build
/// with no team (an unsigned one) has an empty team, and then nothing is ever taken to be ours.
struct OwnIdentity: Sendable, CustomStringConvertible, CustomReflectable {
    let hostBundleID: [UInt8]
    let labSigningID: [UInt8]
    let team: [UInt8]

    /// Our identifiers, or `nil` when one is not of the form an identifier of ours takes: 1 to 255 ASCII letters,
    /// digits, dots and hyphens for the two identifiers, and 0 to 32 letters and digits for the team.
    init?(hostBundleID: [UInt8], labSigningID: [UInt8], team: [UInt8]) {
        guard Self.isIdentifier(hostBundleID), Self.isIdentifier(labSigningID), team.count <= 32,
              team.allSatisfy({ ObservedBytes.isLetter($0) || ObservedBytes.isDigit($0) })
        else {
            return nil
        }
        self.hostBundleID = hostBundleID
        self.labSigningID = labSigningID
        self.team = team
    }

    private static func isIdentifier(_ bytes: [UInt8]) -> Bool {
        (1 ... 255).contains(bytes.count) && bytes.allSatisfy {
            ObservedBytes.isLetter($0) || ObservedBytes.isDigit($0) || $0 == 0x2E || $0 == 0x2D
        }
    }

    /// Fixed text, so that interpolating the value by mistake prints none of the identifiers.
    var description: String {
        "OwnIdentity(not shown)"
    }

    /// No children, so that `dump` and reflection print none of the identifiers either.
    var customMirror: Mirror {
        Mirror(self, children: [])
    }
}

/// The test account's home folder, validated. The client uses it only to make the mute targets
/// of the watch list's home entries and to tell which entry an open was of. It is never opened, read, written to a
/// report, logged or printed. It holds a user name, so it prints as fixed text.
struct HomeFolder: Sendable, CustomStringConvertible, CustomReflectable {
    /// `/Users/`, the folder that holds the accounts' homes.
    static let usersFolder = Array("/Users/".utf8)
    /// The longest account name accepted.
    static let longestName = 64

    let bytes: [UInt8]

    /// The folder, or `nil` unless it is `/Users/` and one name: 1 to 64 ASCII letters, digits, dots, hyphens and
    /// underscores, not starting with a dot, and not `Shared` in any case (the folder that holds the decoys, not a
    /// home; a volume that ignores case finds it by any of them).
    static func validated(_ candidate: Span<CChar>) -> HomeFolder? {
        let start = usersFolder.count
        let nameLength = candidate.count - start
        guard (1 ... longestName).contains(nameLength), ObservedBytes.matches(candidate, at: 0, usersFolder),
              !ObservedBytes.endsFoldingCase(candidate, at: start, with: Array("shared".utf8)),
              UInt8(bitPattern: candidate[start]) != 0x2E
        else {
            return nil
        }
        var bytes = usersFolder
        bytes.reserveCapacity(candidate.count)
        for index in start ..< candidate.count {
            let byte = UInt8(bitPattern: candidate[index])
            guard ObservedBytes.isLetter(byte) || ObservedBytes.isDigit(byte) || byte == 0x2E || byte == 0x2D
                || byte == 0x5F
            else {
                return nil
            }
            bytes.append(byte)
        }
        return HomeFolder(bytes: bytes)
    }

    private init(bytes: [UInt8]) {
        self.bytes = bytes
    }

    var description: String {
        "HomeFolder(not shown)"
    }

    var customMirror: Mirror {
        Mirror(self, children: [])
    }
}
