// SPDX-License-Identifier: Apache-2.0

import Foundation
import Testing

/// Coding helpers shared by the tests. Each value is tried as JSON and as a binary property list.
enum Coding {
    static func throughJSON<Value: Codable>(_ value: Value) throws -> Value {
        try JSONDecoder().decode(Value.self, from: JSONEncoder().encode(value))
    }

    /// A property list cannot hold a bare value at the top, so the value travels inside an array.
    static func throughPropertyList<Value: Codable>(_ value: Value) throws -> Value {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        let decoded = try PropertyListDecoder().decode([Value].self, from: encoder.encode([value]))
        return try #require(decoded.first)
    }

    static func json(_ value: some Encodable) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try #require(String(bytes: encoder.encode(value), encoding: .utf8))
    }

    static func decode<Value: Decodable>(_: Value.Type, fromJSON text: String) throws -> Value {
        try JSONDecoder().decode(Value.self, from: Data(text.utf8))
    }
}
