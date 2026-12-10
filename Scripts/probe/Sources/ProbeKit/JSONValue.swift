// SPDX-License-Identifier: Apache-2.0

/// A JSON document, written by hand so that observed text is escaped the way `Escaping.json` says (the
/// system's encoder leaves direction controls and the C1 control characters as they are) and so that the
/// order of the keys is the order they are given.
enum JSONValue: Equatable {
    case null
    case bool(Bool)
    case integer(Int)
    case string(String)
    case array([JSONValue])
    case object([Member])

    /// One key and its value.
    struct Member: Equatable {
        let key: String
        let value: JSONValue

        init(_ key: String, _ value: JSONValue) {
            self.key = key
            self.value = value
        }
    }

    /// The document, indented by two spaces, without a final line break.
    func rendered() -> String {
        rendered(depth: 0)
    }

    private func rendered(depth: Int) -> String {
        switch self {
        case .null:
            return "null"
        case let .bool(value):
            return value ? "true" : "false"
        case let .integer(value):
            return String(value)
        case let .string(value):
            return Escaping.json(value)
        case let .array(items):
            return Self.wrap(items.map { $0.rendered(depth: depth + 1) }, open: "[", close: "]", depth: depth)
        case let .object(members):
            let lines = members.map { Escaping.json($0.key) + ": " + $0.value.rendered(depth: depth + 1) }
            return Self.wrap(lines, open: "{", close: "}", depth: depth)
        }
    }

    private static func wrap(_ lines: [String], open: String, close: String, depth: Int) -> String {
        guard !lines.isEmpty else {
            return open + close
        }
        let inner = String(repeating: "  ", count: depth + 1)
        let outer = String(repeating: "  ", count: depth)
        return open + "\n" + lines.map { inner + $0 }.joined(separator: ",\n") + "\n" + outer + close
    }
}
