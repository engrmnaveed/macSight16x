// SPDX-License-Identifier: Apache-2.0

/// HTTP/1.1 in clear text, and HTTP/1.0, whose messages are written alike: the first line from RFC 9112 §3 and §4, the
/// headers from its §5 and RFC 9110 §5, the empty line that ends them, and from its §6.3 where the message ends. Its
/// content, or the start of it, stays as bytes.
///
/// A segment says nothing of where its messages end, so the layer knows it only when the message itself says it and
/// all of it is here. A line is read only when its end is here. What may be a credential is hidden (`SecretNames`,
/// `SecretSearch`), and so are the layer's bytes that are not read. Where RFC 9112 lets a reader choose, this one
/// refuses: white space in a target, before a header's colon or before the first header, and a carriage return in a
/// line. It takes two things the RFC does not ask for: a line that ends with a line feed alone (§2.2 allows that), and
/// a status line that ends with its code.
extension LayerDecoder {
    mutating func readHTTP(_ reader: inout FieldReader) throws(LayerStop) -> CarriedBytes? {
        reader.hidesUnread = true
        var framing: HTTPFraming
        if HTTPStartLine.isResponse(reader.ahead) {
            framing = try reader.statusLine()
        } else {
            try reader.requestLine()
            framing = .request
        }
        try reader.headers(&framing, linesLeft: &headerLinesLeft)
        return try Self.content(framing, &reader)
    }

    /// What a message has after its headers, whose end the reader is at.
    ///
    /// Bytes there that start a message are read as one and never called content. They are the next message after an
    /// answer to `HEAD`, and in an answer to `TRACE` they are the request, whose credentials are hidden like any.
    private static func content(
        _ framing: HTTPFraming,
        _ reader: inout FieldReader
    ) throws(LayerStop) -> CarriedBytes? {
        let length = reader.offset - reader.layer.start
        if framing.content == .none || HTTPStartLine.isAhead(reader.ahead, isContent: true) {
            try reader.setLength(length)
            return nil
        }
        guard case let .bytes(count) = framing.content else { return .data(reader.rest, .messageRest) }
        if count <= reader.ahead.count {
            try reader.setLength(length + count)
        }
        return .data(reader.rest, .messageBody)
    }

    /// What the bytes from here on in a TCP segment are: an HTTP message when they start one, and else only bytes.
    mutating func nextInSegment(_ reader: FieldReader) -> CarriedBytes {
        guard HTTPStartLine.isAhead(reader.ahead) else { return .data(reader.rest) }
        guard messagesLeft > 0 else { return .data(reader.rest, .limit) }
        messagesLeft -= 1
        // The message may go on in the next segment, wherever this one ends.
        let message = Stretch(start: reader.rest.start, end: reader.rest.end, wireEnd: nil)
        return CarriedBytes(next: .kind(.http), stretch: message)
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
        let secret = SecretSearch.secret(in: ahead(until: targetEnd), startsWithUserName: true)
        try text(until: targetEnd, .http(.target), hidden: secret.map(HiddenRest.init(http:)))
        try bytes(1, .http(.separator))
        try text(HTTPStartLine.versionLength, .http(.version))
        try bytes(line.end - offset, .http(.lineEnd))
    }

    /// The first line of a response. Gives what its status says of where the message ends.
    mutating func statusLine() throws(LayerStop) -> HTTPFraming {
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
            let secret = SecretSearch.secret(in: ahead(until: line.textEnd))
            try text(until: line.textEnd, .http(.reason), hidden: secret.map(HiddenRest.init(http:)))
        }
        try bytes(line.end - offset, .http(.lineEnd))
        return .response(status: code)
    }

    // MARK: Headers

    /// The headers, up to the empty line that ends them. Each line takes one from `linesLeft`; with none left, the rest
    /// are hidden.
    mutating func headers(_ framing: inout HTTPFraming, linesLeft: inout Int) throws(LayerStop) {
        while linesLeft > 0 {
            let line = HTTPSyntax.Line(ahead)
            if let line, line.textEnd == offset {
                return try bytes(line.end - offset, .http(.headersEnd))
            }
            try group(.http(.header)) { reader throws(LayerStop) in
                try reader.header(in: line, &framing, linesLeft: &linesLeft)
            }
        }
        try headersNotRead(&framing)
    }

    /// One header: its name, a colon, and its value, which may go on in lines that start with white space (RFC 9112
    /// §5.2). `line` is its first, or `nil` when the end of that is not here: then only its name is read.
    private mutating func header(
        in line: HTTPSyntax.Line?,
        _ framing: inout HTTPFraming,
        linesLeft: inout Int
    ) throws(LayerStop) {
        let name = ahead.prefix(while: HTTPSyntax.isTokenCharacter)
        guard !name.isEmpty, ahead[name.endIndex...].first == HTTPSyntax.colon else {
            throw line == nil ? .cutShort : .malformed(.headerLine)
        }
        try text(name.count, .http(.headerName))
        guard var line else { throw .cutShort }
        try bytes(1 + whiteSpace(from: offset + 1), .http(.separator))
        framing.take(name, goesOn(after: line) ? nil : HTTPSyntax.trimmed(ahead(until: line.textEnd)))
        let hidden = hiddenRest(ofValueFrom: line, named: name)
        while true {
            linesLeft -= 1
            // The white space read before this ends at the latest where the line's text does.
            let text = ahead(until: line.textEnd)
            guard HTTPSyntax.isText(text) else { throw .malformed(.headerLine) }
            try self.text(until: HTTPSyntax.trimmed(text).endIndex, .http(.headerValue), hidden: hidden)
            try bytes(line.end - offset, .http(.lineEnd))
            guard linesLeft > 0, let next = ahead.first, HTTPSyntax.isWhiteSpace(next) else { return }
            guard let continued = HTTPSyntax.Line(ahead) else { throw .cutShort }
            line = continued
            try bytes(whiteSpace(from: offset), .http(.separator))
        }
    }

    /// Whether a header goes on in the line after this one, as far as there is one here.
    private func goesOn(after line: HTTPSyntax.Line) -> Bool {
        ahead[line.end...].first.map(HTTPSyntax.isWhiteSpace) == true
    }

    /// What of a header's value is hidden. The value starts here, and `line` is its first line.
    ///
    /// All of its lines are looked through before any is read, as if they were one, because an address may be broken
    /// off at any place. When nothing here says that the last of them is the last, more of it may follow.
    private func hiddenRest(ofValueFrom line: HTTPSyntax.Line, named name: ArraySlice<UInt8>) -> HiddenRest? {
        let text = HTTPSyntax.trimmed(ahead(until: line.textEnd))
        if SecretNames.isSecret(name) || startsWithScheme(line) {
            return HiddenRest(start: offset, name: .http(.headerValue))
        }
        // A structured field says no and yes with a question mark (RFC 8941 §3.3.6).
        if !goesOn(after: line), text.elementsEqual("?0".utf8) || text.elementsEqual("?1".utf8) {
            return nil
        }
        // `Host`, and the likes of `X-Forwarded-Host`, have an address without its `//`.
        let isHost = HTTPSyntax.isName(name.suffix(4), "host")
        return secret(inLinesFrom: line, startsWithUserName: isHost).map(HiddenRest.init(http:))
    }

    /// Whether the value that starts here starts with a scheme that a credential follows. Lines with nothing in them
    /// may come first.
    private func startsWithScheme(_ line: HTTPSyntax.Line) -> Bool {
        var line = line
        var text = HTTPSyntax.trimmed(ahead(until: line.textEnd))
        while text.isEmpty, goesOn(after: line), let next = HTTPSyntax.Line(ahead[line.end...]) {
            text = HTTPSyntax.trimmed(ahead[line.end ..< next.textEnd].drop(while: HTTPSyntax.isWhiteSpace))
            line = next
        }
        return SecretNames.startsWithScheme(text, goesOn: goesOn(after: line))
    }

    private func secret(inLinesFrom line: HTTPSyntax.Line, startsWithUserName: Bool) -> SecretSearch.Secret? {
        var search = SecretSearch(ahead, startsWithUserName: startsWithUserName)
        var line = line
        var start = offset
        while true {
            if let secret = search.look(through: HTTPSyntax.trimmed(ahead[start ..< line.textEnd]).indices) {
                return secret
            }
            guard goesOn(after: line) else { return search.end(isKnown: line.end < ahead.endIndex) }
            start = line.end + whiteSpace(from: line.end)
            guard let continued = HTTPSyntax.Line(ahead[start...]) else {
                // White space at the end of what is here may be at the end of the line.
                let rest = ahead[start...]
                let text = HTTPSyntax.trimmed(rest.last == HTTPSyntax.carriageReturn ? rest.dropLast() : rest)
                return search.look(through: text.indices) ?? search.end(isKnown: false)
            }
            line = continued
        }
    }

    /// How many bytes of white space there are from `index` on.
    private func whiteSpace(from index: Int) -> Int {
        ahead[index...].prefix(while: HTTPSyntax.isWhiteSpace).count
    }

    /// The headers past the most that are read, up to the empty line that ends them.
    private mutating func headersNotRead(_ framing: inout HTTPFraming) throws(LayerStop) {
        var start = offset
        while let line = HTTPSyntax.Line(ahead[start...]) {
            if line.textEnd == start {
                if start > offset {
                    framing.skipHeaders()
                }
                try bytes(start - offset, .http(.headersNotRead), isHidden: true)
                return try bytes(line.end - offset, .http(.headersEnd))
            }
            start = line.end
        }
        try bytes(ahead.count, .http(.headersNotRead), isHidden: true)
        throw .cutShort
    }
}

private extension HiddenRest {
    /// The rest of a text of an HTTP message from a credential on.
    init(http secret: SecretSearch.Secret) {
        let name: LayerFieldName.HTTP = switch secret.reason {
        case .query: .query
        case .userInformation: .userInformation
        case .parameterValue: .parameterValue
        }
        self.init(start: secret.start, name: .http(name))
    }
}
