// SPDX-License-Identifier: Apache-2.0

import Foundation
import Testing

/// Coding helpers shared by the tests. Records cross XPC and are stored, so each is tried as JSON and as a
/// binary property list.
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

    /// The value as a JSON object, so a test can look at its shape or take a field out.
    static func object(_ value: some Encodable) throws -> [String: Any] {
        let object = try JSONSerialization.jsonObject(with: JSONEncoder().encode(value))
        return try #require(object as? [String: Any])
    }

    static func decode<Value: Decodable>(_: Value.Type, from object: [String: Any]) throws -> Value {
        try JSONDecoder().decode(Value.self, from: JSONSerialization.data(withJSONObject: object))
    }

    static func decode<Value: Decodable>(_: Value.Type, fromJSON text: String) throws -> Value {
        try JSONDecoder().decode(Value.self, from: Data(text.utf8))
    }
}
