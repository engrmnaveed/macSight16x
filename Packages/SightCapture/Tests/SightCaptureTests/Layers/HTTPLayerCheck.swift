// SPDX-License-Identifier: Apache-2.0

@testable import SightCapture

/// Checks what must hold for the HTTP layer of any bytes: what may be a credential is hidden, and nothing else is.
/// `SecretTextCheck` works out a second time where one starts.
struct HTTPLayerCheck {
    /// The names whose bytes are always hidden.
    private static let hidden: Set<LayerFieldName> = [
        .http(.query), .http(.userInformation), .http(.parameterValue), .http(.headersNotRead), .undecoded,
    ]
    /// The names of a text, or of the part of one that is hidden.
    private static let texts: Set<LayerFieldName> = [
        .http(.target), .http(.reason), .http(.headerValue), .http(.query), .http(.userInformation),
        .http(.parameterValue),
    ]

    let layer: Layer
    /// The bytes from the start of the packet to the end of the layer.
    let bytes: ArraySlice<UInt8>

    /// The problems of a layer, none when it is right.
    static func problems(of layer: Layer, in tree: LayerTree) -> [String] {
        let check = HTTPLayerCheck(layer: layer, bytes: tree.untrusted(0 ..< layer.range.upperBound))
        let headers = layer.fields.filter { $0.name == .http(.header) }
        let shows = (layer.fields + headers.flatMap(\.parts)).filter {
            hidden.contains($0.name) && $0.value != .hidden
        }
        return shows.map { "\($0.name) is not hidden" } + check.firstLine() + headers.flatMap(check.header)
    }

    /// The problems of a request's target, or of a response's reason.
    private func firstLine() -> [String] {
        let fields = layer.fields.filter { Self.texts.contains($0.name) }
        guard let first = fields.first, let last = fields.last else { return [] }
        let isRequest = layer.fields.first?.name == .http(.method)
        let line = bytes[first.range.lowerBound ..< last.range.upperBound]
        let secret = SecretTextCheck.secret(in: [line], startsWithUserName: isRequest)
        return SecretTextCheck.problems(
            of: fields,
            shown: .http(isRequest ? .target : .reason),
            secret: secret.map { ($0.start, .http($0.name)) }
        )
    }

    private func header(_ header: LayerField) -> [String] {
        guard let name = header.parts.first, name.name == .http(.headerName), case let .text(text) = name.value else {
            return ["a header does not start with its name"]
        }
        let parts = header.parts.filter { Self.texts.contains($0.name) }
        guard !parts.isEmpty else { return [] }
        // A value starts after the colon and the white space there.
        let start = bytes[(name.range.upperBound + 1)...].firstIndex { $0 != 0x20 && $0 != 0x09 } ?? bytes.endIndex
        let (lines, isEndKnown) = lines(from: start)
        var secret: SecretTextCheck.Secret?
        if SecretTextCheck.isSecret(text.untrusted) || Self.startsWithScheme(lines) {
            secret = SecretTextCheck.Secret(start: start, name: .headerValue)
        } else if lines.count > 1 || !["?0", "?1"].contains(Self.text(lines[0])) {
            let isHost = text.untrusted.lowercased().hasSuffix("host")
            secret = SecretTextCheck.secret(in: lines, startsWithUserName: isHost, isEndKnown: isEndKnown)
        }
        return SecretTextCheck.problems(
            of: parts,
            shown: .http(.headerValue),
            secret: secret.map { ($0.start, .http($0.name)) }
        )
    }

    private static func text(_ line: ArraySlice<UInt8>) -> String {
        String(line.map { Character(UnicodeScalar($0)) })
    }

    /// Whether the first word of a value is a scheme that a credential follows, and is not all of the value.
    private static func startsWithScheme(_ lines: [ArraySlice<UInt8>]) -> Bool {
        let lines = lines.drop { $0.isEmpty }
        guard let words = lines.first.map(text)?.split(whereSeparator: { " \t".contains($0) }) else { return false }
        return words.count + lines.count > 2 && ["basic", "bearer"].contains(words.first?.lowercased())
    }

    /// The lines of the value that starts at `start`, without the white space at both ends, and whether the bytes here
    /// say that no more come: a line that does not start with white space has to be after them.
    private func lines(from start: Int) -> (lines: [ArraySlice<UInt8>], isEndKnown: Bool) {
        var lines: [ArraySlice<UInt8>] = []
        var rest = bytes[start...]
        while true {
            let text = rest.drop { $0 == 0x20 || $0 == 0x09 }
            let end = text.firstIndex(of: 0x0A)
            var line = text[..<(end ?? text.endIndex)]
            if line.last == 0x0D {
                line.removeLast()
            }
            while line.last == 0x20 || line.last == 0x09 {
                line.removeLast()
            }
            lines.append(line)
            guard let end else { return (lines, false) }
            rest = bytes[(end + 1)...]
            guard let next = rest.first else { return (lines, false) }
            guard next == 0x20 || next == 0x09 else { return (lines, true) }
        }
    }
}
