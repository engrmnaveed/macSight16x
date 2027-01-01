// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightActorsCore
import SightCore
import Testing

/// Just the JSON Schema keywords in agents.schema.json. Read the instance as JSON, without asking the
/// registry which fields, values or combinations it allows.
private final class Schema: Codable {
    let type: String
    let properties: [String: Schema]?
    let required: [String]?
    let additionalProperties: Bool?
    let items: Schema?
    let minItems: Int?
    let maxItems: Int?
    let uniqueItems: Bool?
    let minimum: Int?
    let maximum: Int?
    let pattern: String?
    let format: String?
    let `enum`: [String]?
    let const: Bool?
    let oneOf: [Schema]?

    func accepts(_ node: DataFileNode) throws -> Bool {
        switch (type, node) {
        case let ("object", .object(members)):
            return try acceptsObject(members)
        case let ("array", .array(values)):
            return try acceptsArray(values)
        case let ("integer", .number(text)):
            guard let number = Int(text) else { return false }
            return number >= minimum ?? .min && number <= maximum ?? .max
        case let ("string", .string(text)):
            return try acceptsString(text)
        case let ("boolean", .bool(value)):
            return const == nil || const == value
        default:
            return false
        }
    }

    private func acceptsObject(_ members: [DataFileMember]) throws -> Bool {
        guard Set(members.map(\.key)).isSuperset(of: required ?? []) else { return false }
        for member in members {
            if let field = properties?[member.key] {
                guard try field.accepts(member.value) else { return false }
            } else if additionalProperties == false {
                return false
            }
        }
        guard let oneOf else { return true }
        return try oneOf.filter { try $0.accepts(.object(members)) }.count == 1
    }

    private func acceptsArray(_ values: [DataFileNode]) throws -> Bool {
        guard values.count >= minItems ?? 0, values.count <= maxItems ?? .max else { return false }
        for (index, value) in values.enumerated() {
            if uniqueItems == true, values[..<index].contains(value) {
                return false
            }
            guard try items?.accepts(value) == true else { return false }
        }
        return true
    }

    private func acceptsString(_ text: String) throws -> Bool {
        if let pattern {
            let regex = try NSRegularExpression(pattern: pattern)
            let range = NSRange(text.startIndex..., in: text)
            guard regex.firstMatch(in: text, range: range)?.range == range else { return false }
        }
        if format == "date" {
            let parts = text.split(separator: "-").compactMap { Int($0) }
            guard parts.count == 3 else { return false }
            let date = DateComponents(year: parts[0], month: parts[1], day: parts[2])
            return date.isValidDate(in: Calendar(identifier: .gregorian))
        }
        return self.enum?.contains(text) ?? true
    }
}

struct RegistrySchemaTests {
    static let root = (0 ..< 5).reduce(URL(filePath: #filePath)) { url, _ in url.deletingLastPathComponent() }

    static func schemaData() throws -> Data {
        try Data(contentsOf: root.appending(path: "Resources/Registry/agents.schema.json"))
    }

    /// Decoding alone silently drops unknown keywords. Only the three annotations may disappear.
    @Test func `every schema keyword survives the test reader`() throws {
        let data = try Self.schemaData()
        var original = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        for key in ["$schema", "title", "description"] {
            original.removeValue(forKey: key)
        }
        let schema = try JSONDecoder().decode(Schema.self, from: data)
        let encoded = try JSONEncoder().encode(schema)
        let read = try #require(JSONSerialization.jsonObject(with: encoded) as? NSDictionary)
        #expect(read.isEqual(to: original), "Teach the test reader each new keyword before using it in the schema.")
    }

    /// A malformed file can try only one spelling of an extra field. Compare the complete sets instead.
    @Test func `each schema object allows exactly the fields the registry reads`() throws {
        let file = try JSONDecoder().decode(Schema.self, from: Self.schemaData())
        let entry = try #require(file.properties?["agents"]?.items)
        let rules = try #require(entry.properties?["match"]?.items?.oneOf)
        let signature = try #require(rules.first { $0.properties?["teamId"] != nil })
        let path = try #require(rules.first { $0.properties?["directory"] != nil })
        #expect(rules.count == 2)
        for (object, example) in [
            (file, File.file()), (entry, File.entry()), (signature, File.signature()), (path, File.path()),
        ] {
            guard case let .object(fields) = example else {
                Issue.record("Expected an object fixture")
                continue
            }
            let names = Set(fields.map(\.0))
            let properties = try #require(object.properties)
            #expect(Set(properties.keys) == names)
            #expect(Set(object.required ?? []) == names)
            #expect(object.additionalProperties == false)
        }
    }

    @Test func `the schema and the registry agree on the shipped file and changes to each kind of object`() throws {
        let schema = try JSONDecoder().decode(Schema.self, from: Self.schemaData())

        func check(_ bytes: [UInt8], accepted: Bool, _ name: String) throws {
            let node = try DataFileReader.read(bytes, limits: RegistryLimits.structure)
            #expect(try schema.accepts(node) == accepted, "Schema: \(name)")
            #expect((File.refusal(bytes) == nil) == accepted, "Registry: \(name)")
        }

        let shipped = try Data(contentsOf: Self.root.appending(path: "Resources/Registry/agents.json"))
        try check(Array(shipped), accepted: true, "agents.json")
        try check(File.file(agents: []).bytes, accepted: true, "empty")
        try check(RegistryCostTests.largest, accepted: true, "256 entries with eight rules each")
        let bot = File.entry(kind: "bot", surface: "service", match: [File.path()], defaultScope: "assistant-bot")
        try check(withEntry(bot).bytes, accepted: true, "bot with a path rule and a host")
        let browser = File.entry(kind: "app", surface: "browser", sessionRoot: false)
        try check(withEntry(browser).bytes, accepted: true, "browser without sessions")

        for fault in FaultCases.rule + FaultCases.placeholder {
            try check(fault.file.bytes, accepted: false, fault.name)
        }
        for (name, invalid) in Self.malformed {
            try check(invalid.bytes, accepted: false, name)
        }
    }

    static let malformed: [(String, JSONValue)] = [
        ("missing list", File.file().with(without: ["agents"])),
        ("unknown field", File.file().with([("extra", 1)])),
        ("newer schema", File.file(schema: 2)),
        ("another kind", File.file(kind: "destinations")),
        ("zero sequence", File.file(sequence: 0)),
        ("long sequence", File.file(sequence: .number("1000000000000000000"))),
        ("boolean sequence", File.file(sequence: true)),
        ("fraction", File.file(sequence: .number("1.5"))),
        ("impossible day", File.file(updated: "2026-02-29")),
        ("early day", File.file(updated: "1969-12-31")),
        ("list type", File.file(agents: File.entry())),
        ("257 entries", File.file(agents: .array(Array(repeating: File.entry(), count: 257)))),
        ("entry type", File.file(agents: [.null])),
        ("unknown entry field", withEntry(File.entry().with([("config", [])]))),
        ("missing vendor", withEntry(File.entry().with(without: ["vendor"]))),
        ("reserved key", withEntry(File.entry(key: "told-agent"))),
        ("long key", withEntry(File.entry(key: .string(String(repeating: "a", count: 65))))),
        ("empty name", withEntry(File.entry(name: ""))),
        ("space in vendor", withEntry(File.entry(vendor: " Example"))),
        ("system", withEntry(File.entry(kind: "system"))),
        ("unknown surface", withEntry(File.entry(surface: "terminal"))),
        ("numeric flag", withEntry(File.entry(sessionRoot: 1))),
        ("app starting sessions", withEntry(File.entry(kind: "app"))),
        ("browser starting sessions", withEntry(File.entry(surface: "browser"))),
        ("no rule", withEntry(File.entry(match: []))),
        ("nine rules", withEntry(File.entry(match: .array((1 ... 9).map { File.signature(id: .string("a\($0)")) })))),
        ("repeated rule", withEntry(File.entry(match: [File.signature(), File.signature()]))),
        ("relative path", withRule(File.path(directory: "bin"))),
        ("slash in name", withRule(File.path(name: "bin/tool"))),
        ("address", withEntry(File.entry(modelHosts: ["127.0.0.1"]))),
        ("17 hosts", withEntry(File.entry(modelHosts: .array((1 ... 17).map { .string("a\($0).example") })))),
        ("repeated host", withEntry(File.entry(modelHosts: ["a.example", "a.example"]))),
        ("wide scope", withEntry(File.entry(defaultScope: "trusted"))),
    ]
}
