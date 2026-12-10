// SPDX-License-Identifier: Apache-2.0

/// The one rule host names are read by (destinations.md §2), in its two forms. Every rule reads one byte; none builds
/// a pattern, and none compares with `String ==`, which treats canonically equivalent text as equal (the Kelvin sign
/// equals the letter `K`).
///
/// - **Observed**: text a program or the network gave. ASCII capitals are folded, and letters, digits, `-` and `_`
///   are allowed anywhere in a label; one label is enough.
/// - **Written**: text a person or a data file wrote. Only lower-case letters, digits and inner hyphens, and at least
///   two labels. Every written name is an observed name, in the same bytes.
///
/// Both refuse an empty name or label, a byte of 0x80 or above, more than 253 bytes or a label of more than 63, a
/// final dot (the observed form drops one first), and a last label that starts with a digit: a URL parser reads a
/// last label that is a number, or `0x` and hex digits, as the end of an IPv4 address, and no top-level domain starts
/// with a digit.
enum HostNameRule {
    enum Form {
        case observed
        case written
    }

    static let dot = UInt8(ascii: ".")
    static let hyphen = UInt8(ascii: "-")
    static let underscore = UInt8(ascii: "_")

    /// Reads the bytes as an observed name in place, dropping one final dot and folding ASCII capitals, and gives
    /// whether they are one.
    static func observed(_ bytes: inout [UInt8]) -> Bool {
        if bytes.last == dot {
            bytes.removeLast()
        }
        guard isObserved(bytes.span) else { return false }
        for index in bytes.indices where isUpperLetter(bytes[index]) {
            bytes[index] = folded(bytes[index])
        }
        return true
    }

    /// Whether the bytes, with no final dot, follow the observed form. Nothing is copied.
    static func isObserved(_ bytes: Span<UInt8>) -> Bool {
        do {
            try check(bytes, form: .observed)
        } catch {
            return false
        }
        return true
    }

    /// Checks the bytes as a written name, or throws the first rule they break.
    static func written(_ bytes: [UInt8]) throws(HostNameRefusal) {
        try check(bytes.span, form: .written)
    }

    /// Checks the bytes against the rule of `form` and throws the first rule they break: empty, not ASCII, too long, a
    /// final dot, then each label from the left (empty, too long, a byte not allowed, a hyphen at an edge), then one
    /// label, then a last label that starts with a digit. It only reads; the observed form's folding is the caller's.
    static func check(_ bytes: Span<UInt8>, form: Form) throws(HostNameRefusal) {
        guard !bytes.isEmpty else { throw .empty }
        // An observed name gives no reason, so it skips this pass: a byte of 0x80 or above is a byte no label allows.
        if form == .written {
            for index in 0 ..< bytes.count where bytes[index] >= 0x80 {
                throw .notASCII
            }
        }
        guard bytes.count <= HostName.maximumBytes else { throw .tooLong }
        guard bytes[bytes.count - 1] != dot else { throw .endsWithDot }
        var labels = 0
        var start = 0
        var lastStart = 0
        while start < bytes.count {
            let end = try checkLabel(bytes, from: start, form: form)
            labels += 1
            lastStart = start
            start = end + 1
        }
        // The last byte is not a dot, so the last label ends the name and the loop has read it.
        guard form == .observed || labels >= 2 else { throw .oneLabel }
        guard !isDigit(bytes[lastStart]) else { throw .lastLabelStartsWithDigit }
    }

    /// Checks the label that starts at `start` and gives the index where it ends: the next dot or the end.
    @inline(__always)
    private static func checkLabel(_ bytes: Span<UInt8>, from start: Int, form: Form) throws(HostNameRefusal) -> Int {
        var end = start
        var allowed = true
        while end < bytes.count, bytes[end] != dot {
            let byte = bytes[end]
            if isLowerLetter(byte) || isDigit(byte) || byte == hyphen {
                // Allowed in both forms.
            } else if form == .observed, isUpperLetter(byte) || byte == underscore {
                // Allowed in observed names only; the observed form folds a capital once the check is done.
            } else {
                allowed = false
            }
            end += 1
        }
        let length = end - start
        guard length > 0 else { throw .labelEmpty }
        guard length <= HostName.maximumLabelBytes else { throw .labelTooLong }
        guard allowed else { throw .byteNotAllowed }
        if form == .written {
            guard bytes[start] != hyphen, bytes[end - 1] != hyphen else { throw .labelHyphenAtEdge }
        }
        return end
    }

    static func isDigit(_ byte: UInt8) -> Bool {
        (UInt8(ascii: "0") ... UInt8(ascii: "9")).contains(byte)
    }

    static func isLowerLetter(_ byte: UInt8) -> Bool {
        (UInt8(ascii: "a") ... UInt8(ascii: "z")).contains(byte)
    }

    static func isUpperLetter(_ byte: UInt8) -> Bool {
        (UInt8(ascii: "A") ... UInt8(ascii: "Z")).contains(byte)
    }

    /// The byte with an ASCII capital made lower case, and any other byte as it is.
    static func folded(_ byte: UInt8) -> UInt8 {
        isUpperLetter(byte) ? byte | 0x20 : byte
    }
}
