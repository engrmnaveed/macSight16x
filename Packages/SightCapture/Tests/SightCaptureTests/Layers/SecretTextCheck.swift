// SPDX-License-Identifier: Apache-2.0

@testable import SightCapture

/// Works out from where on a text is hidden, and why. The rules are written here a second time, and in another way than
/// in `SecretSearch` and `SecretNames`: every escape is replaced first, and then each part of an address that may hold
/// a credential is looked for on its own in the whole text, the user name back from its at sign.
struct SecretTextCheck {
    struct Secret: Equatable {
        /// The index of the first byte that is hidden.
        var start: Int
        /// What the hidden rest is called in an HTTP message.
        var name: LayerFieldName.HTTP
    }

    /// A character of the text: a byte, or what an escape stands for.
    private struct Character {
        var byte: UInt8
        var isEscape: Bool
        /// The index of its first byte.
        var place: Int

        func isOne(of characters: String) -> Bool {
            characters.utf8.contains(byte)
        }

        /// Whether it ends the part of an address that has a user name. An escape never does.
        var endsUserName: Bool {
            !isEscape && isOne(of: "/?# \t\"<>")
        }

        /// Whether it is a control character other than a tab, which counts as white space.
        var isControl: Bool {
            (0 ... 8).contains(byte) || (10 ... 31).contains(byte) || byte == 127
        }
    }

    private var text: [Character] = []
    private var end = 0

    /// What is hidden of a text, whose lines are taken as one. `isEndKnown` says that nothing of it is missing.
    static func secret(
        in lines: [ArraySlice<UInt8>],
        startsWithUserName: Bool = false,
        isEndKnown: Bool = true
    ) -> Secret? {
        var check = SecretTextCheck()
        lines.forEach { check.append($0) }
        // Of two that start at one place, the first says why.
        let found = [
            check.userName(startsWithUserName: startsWithUserName, isEndKnown: isEndKnown), check.parameter,
            check.query,
        ]
        return found.compactMap(\.self).min { $0.start < $1.start }
    }

    /// Whether a name says that its value is hidden.
    static func isSecret(_ name: String) -> Bool {
        let words = [
            "auth", "bearer", "cookie", "credential", "csrf", "dpop", "jwt", "key", "otp", "pass", "pwd", "saml",
            "secret", "sessid", "session", "signature", "ticket", "token", "xsrf", "websocket-protocol",
        ]
        let name = name.lowercased()
        let runs = name.split { !("a" ... "z").contains($0) }
        return name.unicodeScalars.count > 64 || words.contains { name.contains($0) }
            || runs.contains { ["pin", "pw", "sid", "sig"].contains($0) }
    }

    /// Adds a line, with every escape in it replaced: a percent sign that may be escaped itself any number of times,
    /// and two digits that are not those of a percent sign.
    private mutating func append(_ line: ArraySlice<UInt8>) {
        var rest = line
        while let first = rest.popFirst() {
            var character = Character(byte: first, isEscape: false, place: rest.startIndex - 1)
            if first == UInt8(ascii: "%") {
                var digits = rest
                while digits.starts(with: "25".utf8) {
                    digits = digits.dropFirst(2)
                }
                let pair = digits.prefix(2).map { Swift.Character(UnicodeScalar($0)) }
                if pair.count == 2, pair.allSatisfy({ $0.isASCII && $0.isHexDigit }) {
                    character.byte = UInt8(String(pair), radix: 16)!
                    character.isEscape = true
                    rest = digits.dropFirst(2)
                }
            }
            text.append(character)
        }
        end = line.endIndex
    }

    /// Where the character at `index` is, or where the text ends.
    private func place(_ index: Int) -> Int {
        index < text.count ? text[index].place : end
    }

    // MARK: The three parts

    private var query: Secret? {
        text.first { $0.isOne(of: "?#") }.map { Secret(start: $0.place, name: .query) }
    }

    /// A user name: what is before an at sign, back to the first two slashes that nothing comes after which ends one,
    /// or to the start of the text. When more of the text may be missing, the at sign may be in that.
    private func userName(startsWithUserName: Bool, isEndKnown: Bool) -> Secret? {
        var start = 0
        for run in text.split(omittingEmptySubsequences: false, whereSeparator: \.endsUserName) {
            defer { start = run.endIndex + 1 }
            let isLast = run.endIndex == text.count
            guard let atSign = isLast && !isEndKnown ? run.endIndex : run.lastIndex(where: { $0.isOne(of: "@") }) else {
                continue
            }
            let first = (start ... atSign).first { index in
                index == 0 ? startsWithUserName
                    : index > 1 && text[index - 1].isOne(of: "/") && text[index - 2].isOne(of: "/")
            }
            if let first {
                return Secret(start: place(first), name: .userInformation)
            }
        }
        return nil
    }

    /// The value of the first parameter whose name is on the list: the last word before an equals sign, back to what
    /// ends a name.
    private var parameter: Secret? {
        var start = 0
        for index in text.indices where text[index].isOne(of: "/;,&=") {
            defer { start = index + 1 }
            guard text[index].isOne(of: "=") else { continue }
            let words = text[start ..< index].filter { !$0.isControl }.split { $0.isOne(of: " \t") }
            let name = (words.last ?? []).map { Swift.Character(UnicodeScalar($0.byte)) }
            if Self.isSecret(String(name)) {
                return Secret(start: place(index + 1), name: .parameterValue)
            }
        }
        return nil
    }
}

extension SecretTextCheck {
    /// The problems of the fields a text is recorded as, when they are right in place and in length: what is before the
    /// secret has to be shown under its own name, and what is after it hidden under the name the secret has.
    static func problems(
        of fields: some Sequence<LayerField>,
        shown: LayerFieldName,
        secret: (start: Int, name: LayerFieldName)?
    ) -> [String] {
        fields.compactMap { field in
            let start = secret?.start ?? .max
            switch field.value {
            case .text where field.name == shown && field.range.upperBound <= start: return nil
            case .text: return "\(field.name) at \(field.range) shows what is hidden from \(start) on"
            case .hidden where field.name == secret?.name && field.range.lowerBound >= start: return nil
            case .hidden: return "\(field.name) at \(field.range) is hidden, and is shown up to \(start)"
            default: return "\(field.name) at \(field.range) is neither text nor hidden"
            }
        }
    }
}
