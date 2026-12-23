// SPDX-License-Identifier: Apache-2.0

/// Finds where a text from a packet may start to hold a credential. What is before that may be shown, and nothing from
/// it on.
///
/// An address can stand in any text, and anywhere in it, so every text is looked through for the three parts of an
/// address (RFC 3986) that may hold one:
/// - a query or a fragment: from the first `?` or `#` on (§3.4 and §3.5);
/// - a user name, which a password may follow: from the `//` before it on (§3.2.1);
/// - the value of a parameter whose name says that it may be one (`SecretNames`), such as that of `;jsessionid=` in any
///   segment of a path (§3.3).
///
/// A character that is written as a percent sign and two digits (§2.1) is taken for what it stands for, and so is one
/// whose percent sign is written that way itself, because an address inside another is written so. It never ends a user
/// name, because a password has to have its slashes written so.
///
/// Each byte is looked at a fixed number of times.
struct SecretSearch {
    /// What may be a credential.
    enum Reason {
        case query
        case userInformation
        case parameterValue
    }

    /// Where a text is hidden from, and why.
    struct Secret {
        var start: Int
        var reason: Reason
    }

    private let bytes: ArraySlice<UInt8>
    /// Where a user name would start, while one may still be ahead: an `@` says that there is one.
    private var userName: Int?
    /// What was found while a user name before it may still be ahead.
    private var found: Secret?
    /// Where the name starts that an equals sign would give a value.
    private var nameStart: Int
    /// Whether white space came after that name. The next character that may be in a name then starts a new one, unless
    /// it is an equals sign.
    private var isNameOver = false
    private var previous: UInt8 = 0

    /// Looks through text in `bytes`. `startsWithUserName` says that it may start with one, as an address without its
    /// `//` does.
    init(_ bytes: ArraySlice<UInt8>, startsWithUserName: Bool) {
        self.bytes = bytes
        userName = startsWithUserName ? bytes.startIndex : nil
        nameStart = bytes.startIndex
    }

    /// What of a whole text is hidden, `nil` when nothing is.
    static func secret(in text: ArraySlice<UInt8>, startsWithUserName: Bool = false) -> Secret? {
        var search = SecretSearch(text, startsWithUserName: startsWithUserName)
        return search.look(through: text.indices) ?? search.end(isKnown: true)
    }

    /// Looks through the next part of the text, as if it came right after the last one, and stops at what is hidden.
    mutating func look(through part: Range<Int>) -> Secret? {
        var index = part.lowerBound
        while index < part.upperBound {
            let start = index
            let character = character(at: &index, before: part.upperBound)
            if let secret = take(character, start ..< index) {
                return secret
            }
        }
        return nil
    }

    /// What is hidden once every part was looked through. `isKnown` says whether the text ends there. When it may go on
    /// past what is here, a user name that may still be ahead is taken for one.
    func end(isKnown: Bool) -> Secret? {
        if !isKnown, let userName {
            return Secret(start: userName, reason: .userInformation)
        }
        return found
    }

    /// Takes one character, written in the bytes at `place`.
    private mutating func take(_ character: UInt8, _ place: Range<Int>) -> Secret? {
        defer { previous = character }
        // An escape is longer than a byte.
        let isWritten = place.count == 1
        if isNameOver, character != UInt8(ascii: "="), Self.isInName(character) {
            startName(at: place.lowerBound)
        }
        switch character {
        case UInt8(ascii: "@"):
            return userName.map { Secret(start: $0, reason: .userInformation) }
        case UInt8(ascii: "?"), UInt8(ascii: "#"):
            return find(Secret(start: place.lowerBound, reason: .query), endsUserName: isWritten)
        case UInt8(ascii: "="):
            return equalsSign(at: place)
        case UInt8(ascii: "/"):
            return slash(at: place, isWritten: isWritten)
        case UInt8(ascii: ";"), UInt8(ascii: ","), UInt8(ascii: "&"):
            startName(at: place.upperBound)
        case HTTPSyntax.space, HTTPSyntax.tab:
            isNameOver = true
            return isWritten ? endUserName() : nil
        case UInt8(ascii: "\""), UInt8(ascii: "<"), UInt8(ascii: ">"):
            return isWritten ? endUserName() : nil
        default:
            break
        }
        return nil
    }

    private mutating func equalsSign(at place: Range<Int>) -> Secret? {
        defer { startName(at: place.upperBound) }
        guard isNameSecret(until: place.lowerBound) else { return nil }
        return find(Secret(start: place.upperBound, reason: .parameterValue), endsUserName: false)
    }

    private mutating func slash(at place: Range<Int>, isWritten: Bool) -> Secret? {
        startName(at: place.upperBound)
        if isWritten, let secret = endUserName() {
            return secret
        }
        if previous == UInt8(ascii: "/"), userName == nil {
            userName = place.upperBound
        }
        return nil
    }

    private mutating func startName(at index: Int) {
        nameStart = index
        isNameOver = false
    }

    /// Notes what is hidden, and gives it once no user name before it can be ahead.
    private mutating func find(_ secret: Secret, endsUserName: Bool) -> Secret? {
        found = found ?? secret
        return endsUserName ? endUserName() : userName == nil ? found : nil
    }

    /// Says that there was no user name, and gives what was found meanwhile.
    private mutating func endUserName() -> Secret? {
        userName = nil
        return found
    }

    /// Whether the name from `nameStart` up to `end` says that its value may be a credential. What may not be in a name
    /// is left out of it.
    private func isNameSecret(until end: Int) -> Bool {
        var name: [UInt8] = []
        var index = nameStart
        while index < end, name.count <= SecretNames.limit {
            let character = character(at: &index, before: end)
            if Self.isInName(character) {
                name.append(character)
            }
        }
        return SecretNames.isSecret(name)
    }

    /// Whether a character may be in a name: any but white space, which ends one, and the control characters, which are
    /// passed over in a name and after it. Those that end a line are among them.
    private static func isInName(_ character: UInt8) -> Bool {
        character > HTTPSyntax.space && character != 0x7F
    }

    /// The character at `index`, which moves past it: a byte, or what a percent sign and two digits stand for. When
    /// they stand for a percent sign and two digits follow, those say what it stands for in turn.
    private func character(at index: inout Int, before end: Int) -> UInt8 {
        let byte = bytes[index]
        index += 1
        guard byte == UInt8(ascii: "%") else { return byte }
        var digits = index
        while digits + 1 < end, let high = Self.digit(bytes[digits]), let low = Self.digit(bytes[digits + 1]) {
            let value = high << 4 | low
            digits += 2
            if value != UInt8(ascii: "%") {
                index = digits
                return value
            }
        }
        return byte
    }

    /// What a hexadecimal digit counts.
    private static func digit(_ byte: UInt8) -> UInt8? {
        switch byte {
        case 0x30 ... 0x39: byte - 0x30
        case 0x41 ... 0x46: byte - 0x37
        case 0x61 ... 0x66: byte - 0x57
        default: nil
        }
    }
}
