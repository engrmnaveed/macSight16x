// SPDX-License-Identifier: Apache-2.0

/// Where an HTTP message ends, as its status or its headers say it (RFC 9112 §6.3).
///
/// Content sent in chunks says where it ends itself. That is not read, so for such a message nothing here says it. An
/// answer to `HEAD` ends at its headers whatever they say, and an answer does not say what it answers.
struct HTTPFraming {
    /// What a message has after its headers.
    enum Content: Equatable {
        /// Nothing: the message ends there.
        case none
        /// Content of so many bytes, at least one.
        case bytes(Int)
        /// Nothing that is read says.
        case unknown
    }

    /// The most digits of a length that is read, so that no sum with it can overflow.
    private static let digitLimit = 15

    private let isRequest: Bool
    /// Whether it is an answer whose status says that it has no content: 1xx, 204 or 304.
    private let isWithoutContent: Bool
    private var length: Int?
    private var isUnclear = false

    private init(isRequest: Bool, isWithoutContent: Bool) {
        self.isRequest = isRequest
        self.isWithoutContent = isWithoutContent
    }

    static let request = HTTPFraming(isRequest: true, isWithoutContent: false)

    /// An answer with this status, which is three digits.
    static func response(status: ArraySlice<UInt8>) -> HTTPFraming {
        let isWithoutContent = status.first == UInt8(ascii: "1")
            || status.elementsEqual("204".utf8) || status.elementsEqual("304".utf8)
        return HTTPFraming(isRequest: false, isWithoutContent: isWithoutContent)
    }

    var content: Content {
        if isWithoutContent {
            return .none
        }
        if isUnclear {
            return .unknown
        }
        guard let length else { return isRequest ? .none : .unknown }
        return length == 0 ? .none : .bytes(length)
    }

    /// Takes a header, whose value is `nil` when it is written in several lines.
    mutating func take(_ name: ArraySlice<UInt8>, _ value: ArraySlice<UInt8>?) {
        if HTTPSyntax.isName(name, "transfer-encoding") {
            isUnclear = true
        } else if HTTPSyntax.isName(name, "content-length") {
            let stated = value.flatMap(Self.number)
            isUnclear = isUnclear || stated == nil || length != nil && length != stated
            length = stated
        }
    }

    /// Says that the message has headers that were not read.
    mutating func skipHeaders() {
        isUnclear = true
    }

    private static func number(_ text: ArraySlice<UInt8>) -> Int? {
        guard !text.isEmpty, text.count <= digitLimit, text.allSatisfy(HTTPSyntax.isDigit) else { return nil }
        return text.reduce(0) { $0 * 10 + Int($1 - 0x30) }
    }
}
