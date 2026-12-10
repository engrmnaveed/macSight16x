// SPDX-License-Identifier: Apache-2.0

// Frozen copies of the host-name rules as they were before M2-09 made them one (`HostName` in `SightCore`). They
// are here only so that the differential test (`OneHostNameDifferentialTests`) can hold the single rule to every
// answer the old copies gave. They go once this ships: when the pull request that made the rule one has merged,
// its review is done, and a release has carried it. Nothing outside this test target may use them.

import SightCore
@testable import SightPolicy

/// The byte helpers the old copies shared, copied with them.
enum FrozenBytes {
    static let dot = UInt8(ascii: ".")
    static let hyphen = UInt8(ascii: "-")
    static let underscore = UInt8(ascii: "_")

    static func isDigit(_ byte: UInt8) -> Bool {
        (UInt8(ascii: "0") ... UInt8(ascii: "9")).contains(byte)
    }

    static func isLowerLetter(_ byte: UInt8) -> Bool {
        (UInt8(ascii: "a") ... UInt8(ascii: "z")).contains(byte)
    }

    static func isUpperLetter(_ byte: UInt8) -> Bool {
        (UInt8(ascii: "A") ... UInt8(ascii: "Z")).contains(byte)
    }

    static func folded(_ byte: UInt8) -> UInt8 {
        isUpperLetter(byte) ? byte | 0x20 : byte
    }
}

/// `HostName.init?(_:)` in `SightNet`, as merged with the public suffix rules (pull request 69).
enum FrozenHostName {
    // The copy keeps the old code branch for branch, so the complexity rule does not fit it.
    // swiftlint:disable:next cyclomatic_complexity
    static func observe(_ observed: ObservedString) -> [UInt8]? {
        guard !observed.isTruncated else { return nil }
        let text = observed.untrusted.utf8
        guard text.count <= 253 + 1 else { return nil }
        var bytes = Array(text)
        if bytes.last == FrozenBytes.dot {
            bytes.removeLast()
        }
        guard !bytes.isEmpty, bytes.count <= 253 else { return nil }
        var labelLength = 0
        var lastLabelStartsWithDigit = false
        for index in bytes.indices {
            let byte = bytes[index]
            if byte == FrozenBytes.dot {
                guard labelLength > 0 else { return nil }
                labelLength = 0
                continue
            }
            guard FrozenBytes.isLowerLetter(byte) || FrozenBytes.isUpperLetter(byte) || FrozenBytes.isDigit(byte)
                || byte == FrozenBytes.hyphen || byte == FrozenBytes.underscore else { return nil }
            if labelLength == 0 {
                lastLabelStartsWithDigit = FrozenBytes.isDigit(byte)
            }
            labelLength += 1
            guard labelLength <= 63 else { return nil }
            bytes[index] = FrozenBytes.folded(byte)
        }
        guard labelLength > 0, !lastLabelStartsWithDigit else { return nil }
        return bytes
    }
}

/// `ObservedName.init?(_:)` in `SightPolicy`, as merged with the policy model (pull request 62).
enum FrozenObservedName {
    static let placeholder = "<observed name>"

    static func observe(_ observed: ObservedString) -> [UInt8]? {
        guard !observed.isTruncated else { return nil }
        var bytes = Array(observed.untrusted.utf8)
        if bytes.last == FrozenBytes.dot {
            bytes.removeLast()
        }
        guard !bytes.isEmpty, bytes.count <= 253 else { return nil }
        var labelLength = 0
        var lastLabelStartsWithDigit = false
        for index in bytes.indices {
            let byte = bytes[index]
            if byte == FrozenBytes.dot {
                guard labelLength > 0 else { return nil }
                labelLength = 0
                continue
            }
            guard byte < 0x80, FrozenBytes.isLowerLetter(byte) || FrozenBytes.isUpperLetter(byte)
                || FrozenBytes.isDigit(byte) || byte == FrozenBytes.hyphen || byte == FrozenBytes.underscore
            else { return nil }
            if labelLength == 0 {
                lastLabelStartsWithDigit = FrozenBytes.isDigit(byte)
            }
            labelLength += 1
            guard labelLength <= 63 else { return nil }
            bytes[index] = FrozenBytes.folded(byte)
        }
        guard labelLength > 0, !lastLabelStartsWithDigit else { return nil }
        return bytes
    }

    /// `ObservedName.isWithin(_:)`: equal, or ending in a dot followed by `domain`, compared from the end.
    static func isWithin(_ name: [UInt8], _ domain: [UInt8]) -> Bool {
        guard name.count >= domain.count else { return false }
        var nameIndex = name.count
        var suffixIndex = domain.count
        while suffixIndex > 0 {
            nameIndex -= 1
            suffixIndex -= 1
            guard name[nameIndex] == domain[suffixIndex] else { return false }
        }
        return nameIndex == 0 || name[nameIndex - 1] == FrozenBytes.dot
    }
}

/// `DomainName.init(_:)` and `DomainName.init(typed:)` in `SightPolicy`, as merged with the policy model, with the
/// refusal each gave.
enum FrozenDomainName {
    static func parse(_ text: String) -> Result<[UInt8], ModelRefusal> {
        Result { () throws(ModelRefusal) in try check(Array(text.utf8)) }
    }

    static func typed(_ text: String) -> Result<[UInt8], ModelRefusal> {
        var bytes = text.utf8.map(FrozenBytes.folded)
        if bytes.count > 1, bytes.last == FrozenBytes.dot {
            bytes.removeLast()
        }
        return Result { () throws(ModelRefusal) in try check(bytes) }
    }

    // The copy keeps the old code branch for branch, so the complexity rule does not fit it.
    // swiftlint:disable:next cyclomatic_complexity
    private static func check(_ bytes: [UInt8]) throws(ModelRefusal) -> [UInt8] {
        guard !bytes.isEmpty else { throw .nameEmpty }
        guard bytes.allSatisfy({ $0 < 0x80 }) else { throw .nameNotASCII }
        guard bytes.count <= 253 else { throw .nameTooLong }
        guard bytes.last != FrozenBytes.dot else { throw .nameEndsWithDot }
        let labels = bytes.split(separator: FrozenBytes.dot, omittingEmptySubsequences: false)
        for label in labels {
            guard let first = label.first, let last = label.last else { throw .labelEmpty }
            guard label.count <= 63 else { throw .labelTooLong }
            guard label.allSatisfy({
                FrozenBytes.isLowerLetter($0) || FrozenBytes.isDigit($0) || $0 == FrozenBytes.hyphen
            }) else { throw .nameByteNotAllowed }
            guard first != FrozenBytes.hyphen, last != FrozenBytes.hyphen else { throw .labelHyphenAtEdge }
        }
        guard labels.count >= 2 else { throw .nameHasOneLabel }
        guard let lastLabel = labels.last, let start = lastLabel.first, !FrozenBytes.isDigit(start) else {
            throw .lastLabelStartsWithDigit
        }
        return bytes
    }
}

/// `NameSourceText.hostName(_:)` in `SightNet`, the rule the TLS ClientHello parser gave a server name by, and, one
/// label at a time, the rule the DNS answer parser read names by (M2-08 part 1).
enum FrozenNameSourceText {
    /// The server name as the parser gave it: lowercased, a final dot kept as sent.
    static func hostName(_ text: [UInt8]) -> [UInt8]? {
        var end = text.count
        if end > 0, text[end - 1] == FrozenBytes.dot {
            end -= 1
        }
        guard end > 0, end <= 253 else { return nil }
        var name: [UInt8] = []
        var labelBytes = 0
        for index in 0 ..< end {
            let byte = FrozenBytes.folded(text[index])
            if byte == FrozenBytes.dot {
                guard labelBytes > 0 else { return nil }
                labelBytes = 0
            } else {
                guard isNameByte(byte), labelBytes < 63 else { return nil }
                labelBytes += 1
            }
            name.append(byte)
        }
        guard labelBytes > 0 else { return nil }
        if end < text.count {
            name.append(FrozenBytes.dot)
        }
        return name
    }

    /// Whether a lowercased byte may be part of a label.
    static func isNameByte(_ byte: UInt8) -> Bool {
        FrozenBytes.isLowerLetter(byte) || FrozenBytes.isDigit(byte) || byte == FrozenBytes.hyphen
            || byte == FrozenBytes.underscore
    }

    /// Whether the DNS answer parser found a name of these labels usable: every byte of every label a name byte once
    /// lowercased, and not the root.
    static func isUsableDNSName(_ labels: [[UInt8]]) -> Bool {
        !labels.isEmpty && labels.allSatisfy { $0.allSatisfy { isNameByte(FrozenBytes.folded($0)) } }
    }
}

/// `RegistryText.isHost(_:)` in `SightActorsCore`: a model host in a registry file (M2-02).
enum FrozenRegistryText {
    static func isHost(_ text: String) -> Bool {
        let bytes = Array(text.utf8)
        guard (1 ... 253).contains(bytes.count) else { return false }
        let labels = bytes.split(separator: FrozenBytes.dot, omittingEmptySubsequences: false)
        guard labels.count >= 2, let last = labels.last, let start = last.first, !FrozenBytes.isDigit(start) else {
            return false
        }
        return labels.allSatisfy { label in
            (1 ... 63).contains(label.count) && label.first != FrozenBytes.hyphen && label.last != FrozenBytes.hyphen
                && label
                .allSatisfy { FrozenBytes.isLowerLetter($0) || FrozenBytes.isDigit($0) || $0 == FrozenBytes.hyphen }
        }
    }
}
