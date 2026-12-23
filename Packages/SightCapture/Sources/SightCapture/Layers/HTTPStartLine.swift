// SPDX-License-Identifier: Apache-2.0

/// Recognizes the first line of an HTTP/1.x message. No port says that a segment carries HTTP, so its bytes have to.
enum HTTPStartLine {
    /// The version's bytes but for its last digit.
    private static let version = Array("HTTP/1.".utf8)
    /// How long a version is: its name, a slash, a digit, a dot and a digit (RFC 9112 §2.3).
    static let versionLength = 8
    /// The longest method that is taken for one. Those of RFC 9110 §9.3 have at most seven letters.
    private static let methodLimit = 32
    /// The methods of RFC 9110 §9.3 and RFC 5789. A line whose end is not here has to start with one of them.
    private static let methods = [
        "GET", "HEAD", "POST", "PUT", "DELETE", "CONNECT", "OPTIONS", "TRACE", "PATCH",
    ].map { Array($0.utf8) }

    /// Whether these bytes start a message. `isContent` says that they are where a message's content should be. A
    /// request then needs both a known method and the end of its line, because content that is text may look like one
    /// that has only one of the two.
    static func isAhead(_ bytes: ArraySlice<UInt8>, isContent: Bool = false) -> Bool {
        isResponse(bytes) || isRequest(bytes, isContent: isContent)
    }

    /// Whether they start with a version and a space, as a response does.
    static func isResponse(_ bytes: ArraySlice<UInt8>) -> Bool {
        isVersion(bytes.prefix(versionLength)) && bytes.dropFirst(versionLength).first == HTTPSyntax.space
    }

    /// Whether they start with a line that starts with a method and ends with a version, each with a space of its own,
    /// or with a method that is known when the line's end is not here.
    private static func isRequest(_ bytes: ArraySlice<UInt8>, isContent: Bool) -> Bool {
        let method = bytes.prefix(methodLimit).prefix(while: HTTPSyntax.isTokenCharacter)
        guard !method.isEmpty, bytes[method.endIndex...].first == HTTPSyntax.space else { return false }
        let isKnown = methods.contains { $0.elementsEqual(method) }
        guard let line = HTTPSyntax.Line(bytes) else { return isKnown && !isContent }
        guard isKnown || !isContent else { return false }
        let version = bytes[..<line.textEnd].suffix(versionLength)
        let space = version.startIndex - 1
        return isVersion(version) && space > method.endIndex && bytes[space] == HTTPSyntax.space
    }

    private static func isVersion(_ bytes: ArraySlice<UInt8>) -> Bool {
        bytes.count == versionLength && bytes.starts(with: version) && bytes.last.map(HTTPSyntax.isDigit) == true
    }
}
