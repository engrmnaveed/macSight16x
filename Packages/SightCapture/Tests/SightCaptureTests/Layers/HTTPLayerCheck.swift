// SPDX-License-Identifier: Apache-2.0

@testable import SightCapture

/// Checks what must hold for the HTTP layer of any bytes: what may be a credential is hidden, and what is hidden may be
/// one. The rules are written here a second time, and in another way than in `HTTPSecrets`.
enum HTTPLayerCheck {
    private static let words = [
        "auth", "cookie", "credential", "csrf", "dpop", "jwt", "key", "otp", "pass", "pwd", "secret", "session",
        "signature", "token", "xsrf", "websocket-protocol",
    ]

    /// The names whose bytes are always hidden.
    private static let hidden: Set<LayerFieldName> = [
        .http(.query), .http(.userInformation), .http(.headersNotRead), .undecoded,
    ]

    /// The problems of a layer, none when it is right.
    static func problems(of layer: Layer) -> [String] {
        let headers = layer.fields.filter { $0.name == .http(.header) }
        let lines = headers.flatMap(\.parts).count { $0.name == .http(.lineEnd) }
        var problems = lines > LayerLimits.headerLines ? ["\(lines) lines of headers"] : []
        for field in layer.fields.filter({ $0.name != .http(.header) }) + headers.flatMap(\.parts) {
            if hidden.contains(field.name), field.value != .hidden {
                problems.append("\(field.name) is not hidden")
            }
        }
        problems += layer.fields.filter { $0.name == .http(.target) }.flatMap { shown($0, startsWithAuthority: true) }
        return problems + headers.flatMap(Self.problems(ofHeader:))
    }

    private static func problems(ofHeader header: LayerField) -> [String] {
        guard let name = header.parts.first, name.name == .http(.headerName), case let .text(text) = name.value else {
            return ["a header does not start with its name"]
        }
        let lowercased = text.untrusted.lowercased()
        let isSecret = name.range.count > 64 || words.contains { lowercased.contains($0) }
        let values = header.parts.filter { $0.name == .http(.headerValue) }
        let isHidden = values.contains { $0.value == .hidden }
        if isSecret {
            let shows = values.contains { $0.value != .hidden }
            return shows ? ["the value of a header that may carry a credential is shown"] : []
        }
        return (isHidden ? ["the value of a header that says nothing of a credential is hidden"] : [])
            + values.flatMap { shown($0, startsWithAuthority: lowercased == "host") }
    }

    /// The problems of text that is shown.
    private static func shown(_ field: LayerField, startsWithAuthority: Bool) -> [String] {
        guard case let .text(text) = field.value else { return ["\(field.name) is neither text nor hidden"] }
        let shown = text.untrusted
        var problems: [String] = []
        if shown.contains(where: { "?#".contains($0) }), shown != "?0", shown != "?1" {
            problems.append("\(field.name) shows a query")
        }
        guard shown.contains("@") else { return problems }
        let authority = shown.contains(#/\/\/[^\/?#\ \t"<>]*@/#)
        if authority || startsWithAuthority && shown.prefixMatch(of: #/[^\/?#\ \t"<>]*@/#) != nil {
            problems.append("\(field.name) shows a user name")
        }
        return problems
    }
}
