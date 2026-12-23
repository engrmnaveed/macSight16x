// SPDX-License-Identifier: Apache-2.0

/// HTTP/1.1 in clear text, and HTTP/1.0, whose messages are written alike: the first line from RFC 9112 §3 and §4, the
/// headers from its §5 and RFC 9110 §5, and the empty line that ends them. What follows is the message's content, or
/// its start, and stays as bytes.
///
/// Nothing in a segment says how long its message is, so the layer never knows whether it goes on. A line is read only
/// when its end is here. What may be a credential is hidden (`HTTPSecrets`), and so are the layer's bytes that are not
/// read. Where RFC 9112 lets a reader choose, this one refuses: white space in a target, before a header's colon or
/// before the first header, and a carriage return in a line. It takes two things the RFC does not ask for: a line that
/// ends with a line feed alone (§2.2 allows that), and a status line that ends with its code.
extension LayerDecoder {
    mutating func readHTTP(_ reader: inout FieldReader) throws(LayerStop) -> CarriedBytes? {
        reader.hidesUnread = true
        if HTTPStartLine.isResponse(reader.ahead) {
            try reader.statusLine()
        } else {
            try reader.requestLine()
        }
        try reader.headers()
        return .data(reader.rest, .messageBody)
    }
}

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

    /// Whether these bytes start a message.
    static func isAhead(_ bytes: ArraySlice<UInt8>) -> Bool {
        isResponse(bytes) || isRequest(bytes)
    }

    /// Whether they start with a version and a space, as a response does.
    static func isResponse(_ bytes: ArraySlice<UInt8>) -> Bool {
        isVersion(bytes.prefix(versionLength)) && bytes.dropFirst(versionLength).first == HTTPSyntax.space
    }

    /// Whether they start with a line that starts with a method and ends with a version, each with a space of its own,
    /// or with a method that is known when the line's end is not here.
    private static func isRequest(_ bytes: ArraySlice<UInt8>) -> Bool {
        let method = bytes.prefix(methodLimit).prefix(while: HTTPSyntax.isTokenCharacter)
        guard !method.isEmpty, bytes[method.endIndex...].first == HTTPSyntax.space else { return false }
        guard let line = HTTPSyntax.Line(bytes) else { return methods.contains { $0.elementsEqual(method) } }
        let version = bytes[..<line.textEnd].suffix(versionLength)
        let space = version.startIndex - 1
        return isVersion(version) && space > method.endIndex && bytes[space] == HTTPSyntax.space
    }

    private static func isVersion(_ bytes: ArraySlice<UInt8>) -> Bool {
        bytes.count == versionLength && bytes.starts(with: version) && bytes.last.map(HTTPSyntax.isDigit) == true
    }
}

/// The characters HTTP gives a meaning.
enum HTTPSyntax {
    static let space = UInt8(ascii: " ")
    static let tab = UInt8(ascii: "\t")
    static let colon = UInt8(ascii: ":")
    static let lineFeed = UInt8(ascii: "\n")
    static let carriageReturn = UInt8(ascii: "\r")

    /// A line whose end is here.
    struct Line {
        /// The index just past its text.
        var textEnd: Int
        /// The index just past the characters that end it: a line feed, and a carriage return before it if there is
        /// one (RFC 9112 §2.2).
        var end: Int

        /// The first line of `bytes`, or `nil` when its end is not in them.
        init?(_ bytes: ArraySlice<UInt8>) {
            guard let lineFeed = bytes.firstIndex(of: HTTPSyntax.lineFeed) else { return nil }
            end = lineFeed + 1
            textEnd = bytes[..<lineFeed].last == HTTPSyntax.carriageReturn ? lineFeed - 1 : lineFeed
        }
    }

    static func isDigit(_ byte: UInt8) -> Bool {
        (0x30 ... 0x39).contains(byte)
    }

    /// The characters of a method and of a header's name (RFC 9110 §5.6.2).
    static func isTokenCharacter(_ byte: UInt8) -> Bool {
        switch byte {
        case 0x30 ... 0x39, 0x41 ... 0x5A, 0x61 ... 0x7A: true
        case UInt8(ascii: "!"), 0x23 ... 0x27, UInt8(ascii: "*"), UInt8(ascii: "+"), UInt8(ascii: "-"),
             UInt8(ascii: "."), 0x5E ... 0x60, UInt8(ascii: "|"), UInt8(ascii: "~"): true
        default: false
        }
    }

    static func isWhiteSpace(_ byte: UInt8) -> Bool {
        byte == space || byte == tab
    }

    /// Whether a line's text has none of the characters a value may never have (RFC 9110 §5.5). Of the control
    /// characters that is the carriage return and the zero; a reader may keep the others.
    static func isText(_ bytes: ArraySlice<UInt8>) -> Bool {
        bytes.allSatisfy { $0 != carriageReturn && $0 != 0 }
    }
}

private extension FieldReader {
    /// The bytes from here up to `end`, which are here.
    func ahead(until end: Int) -> ArraySlice<UInt8> {
        ahead[offset ..< end]
    }

    // MARK: The first line

    mutating func requestLine() throws(LayerStop) {
        try text(ahead.prefix { $0 != HTTPSyntax.space }.count, .http(.method))
        try bytes(1, .http(.separator))
        guard let line = HTTPSyntax.Line(ahead) else { throw .cutShort }
        let targetEnd = line.textEnd - HTTPStartLine.versionLength - 1
        // No white space is allowed in a target (RFC 9112 §3.2), nor any other control character (RFC 3986 §2).
        guard targetEnd > offset, ahead(until: targetEnd).allSatisfy({ $0 > 0x20 && $0 != 0x7F }) else {
            throw .malformed(.startLine)
        }
        let shown = HTTPSecrets.shown(ahead(until: targetEnd), startsWithAuthority: true)
        try text(shown.count, .http(.target))
        if let rest = shown.rest {
            try bytes(targetEnd - offset, .http(rest), isHidden: true)
        }
        try bytes(1, .http(.separator))
        try text(HTTPStartLine.versionLength, .http(.version))
        try bytes(line.end - offset, .http(.lineEnd))
    }

    mutating func statusLine() throws(LayerStop) {
        try text(HTTPStartLine.versionLength, .http(.version))
        try bytes(1, .http(.separator))
        guard let line = HTTPSyntax.Line(ahead) else { throw .cutShort }
        let rest = ahead(until: line.textEnd)
        let code = rest.prefix(3)
        let reason = rest.dropFirst(3)
        guard code.count == 3, code.allSatisfy(HTTPSyntax.isDigit), reason.isEmpty || reason.first == HTTPSyntax.space,
              HTTPSyntax.isText(reason)
        else {
            throw .malformed(.startLine)
        }
        try text(3, .http(.statusCode))
        if !reason.isEmpty {
            try bytes(1, .http(.separator))
            try text(line.textEnd - offset, .http(.reason))
        }
        try bytes(line.end - offset, .http(.lineEnd))
    }

    // MARK: Headers

    /// The headers, up to the empty line that ends them.
    mutating func headers() throws(LayerStop) {
        var linesLeft = LayerLimits.headerLines
        while linesLeft > 0 {
            let line = HTTPSyntax.Line(ahead)
            if let line, line.textEnd == offset {
                return try bytes(line.end - offset, .http(.headersEnd))
            }
            try group(.http(.header)) { reader throws(LayerStop) in
                try reader.header(in: line, &linesLeft)
            }
        }
        try headersNotRead()
    }

    /// One header: its name, a colon, and its value, which may go on in lines that start with white space (RFC 9112
    /// §5.2). `line` is its first, or `nil` when the end of that is not here: then only its name is read.
    private mutating func header(in line: HTTPSyntax.Line?, _ linesLeft: inout Int) throws(LayerStop) {
        let name = ahead.prefix(while: HTTPSyntax.isTokenCharacter)
        guard !name.isEmpty, ahead[name.endIndex...].first == HTTPSyntax.colon else {
            throw line == nil ? .cutShort : .malformed(.headerLine)
        }
        try text(name.count, .http(.headerName))
        guard var line else { throw .cutShort }
        try bytes(1 + whiteSpace(from: offset + 1), .http(.separator))
        var hidden: LayerFieldName.HTTP? = HTTPSecrets.hidesValue(ofHeader: name) ? .headerValue : nil
        let isHost = name.elementsEqual("host".utf8) { $0 | 0x20 == $1 }
        while true {
            linesLeft -= 1
            try value(in: line, startsWithAuthority: isHost, hidden: &hidden)
            guard linesLeft > 0, let next = ahead.first, HTTPSyntax.isWhiteSpace(next) else { return }
            guard let continued = HTTPSyntax.Line(ahead) else { throw .cutShort }
            line = continued
            try bytes(whiteSpace(from: offset), .http(.separator))
        }
    }

    /// The part of a value that one line has. `hidden` says what the rest of the value is once some of it is hidden.
    private mutating func value(
        in line: HTTPSyntax.Line,
        startsWithAuthority: Bool,
        hidden: inout LayerFieldName.HTTP?
    ) throws(LayerStop) {
        // The white space read before this ends at the latest where the line's text does.
        let text = ahead(until: line.textEnd)
        guard HTTPSyntax.isText(text) else { throw .malformed(.headerLine) }
        let count = text.lastIndex { !HTTPSyntax.isWhiteSpace($0) }.map { $0 + 1 - offset } ?? 0
        let end = offset + count
        if hidden == nil {
            let shown = HTTPSecrets.shown(text.prefix(count), startsWithAuthority: startsWithAuthority)
            try self.text(shown.count, .http(.headerValue))
            hidden = shown.rest
        }
        if let hidden {
            try bytes(end - offset, .http(hidden), isHidden: true)
        }
        try bytes(line.end - offset, .http(.lineEnd))
    }

    /// How many bytes of white space there are from `index` on.
    private func whiteSpace(from index: Int) -> Int {
        ahead[index...].prefix(while: HTTPSyntax.isWhiteSpace).count
    }

    /// The headers past the most that are read, up to the empty line that ends them.
    private mutating func headersNotRead() throws(LayerStop) {
        var start = offset
        while let line = HTTPSyntax.Line(ahead[start...]) {
            if line.textEnd == start {
                try bytes(start - offset, .http(.headersNotRead), isHidden: true)
                return try bytes(line.end - offset, .http(.headersEnd))
            }
            start = line.end
        }
        try bytes(ahead.count, .http(.headersNotRead), isHidden: true)
        throw .cutShort
    }
}
