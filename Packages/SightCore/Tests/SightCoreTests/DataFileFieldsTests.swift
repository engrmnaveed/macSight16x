// SPDX-License-Identifier: Apache-2.0

import SightCore
import Testing

/// The fields of an object in a data file, which moved from the agent registry to SightCore in M2-09.
@Suite("Fields of a data file")
struct DataFileFieldsTests {
    static let object = DataFileNode.object([
        DataFileMember(key: "name", value: .string("Example")),
        DataFileMember(key: "flag", value: .bool(true)),
        DataFileMember(key: "list", value: .array([.null])),
        DataFileMember(key: "count", value: .number("3")),
        DataFileMember(key: "caf\u{E9}", value: .null),
    ])

    /// What a read gives, or its refusal.
    static func refusal(_ read: () throws(DataFileFieldRefusal) -> some Any) -> DataFileFieldRefusal? {
        do {
            _ = try read()
            return nil
        } catch {
            return error
        }
    }

    @Test func `each field is read by its key, as its type`() throws {
        let fields = try DataFileFields(Self.object)

        #expect(try fields.string("name") == "Example")
        #expect(try fields.bool("flag"))
        #expect(try fields.array("list") == [.null])
        #expect(try fields.value("count") == .number("3"))
        #expect(fields.members.count == 5)
    }

    @Test(arguments: [DataFileNode.array([]), .string("x"), .number("1"), .bool(false), .null])
    func `a value that is not an object has no fields`(_ node: DataFileNode) {
        #expect(Self.refusal { () throws(DataFileFieldRefusal) in try DataFileFields(node) } == .wrongType)
    }

    @Test func `a field of another type is the wrong type`() throws {
        let fields = try DataFileFields(Self.object)

        #expect(Self.refusal { () throws(DataFileFieldRefusal) in try fields.string("flag") } == .wrongType)
        #expect(Self.refusal { () throws(DataFileFieldRefusal) in try fields.bool("name") } == .wrongType)
        #expect(Self.refusal { () throws(DataFileFieldRefusal) in try fields.array("count") } == .wrongType)
    }

    @Test func `a field that is not there is missing, whatever its type`() throws {
        let fields = try DataFileFields(Self.object)

        #expect(Self.refusal { () throws(DataFileFieldRefusal) in try fields.value("other") } == .missingField)
        #expect(Self.refusal { () throws(DataFileFieldRefusal) in try fields.string("other") } == .missingField)
        #expect(Self.refusal { () throws(DataFileFieldRefusal) in try fields.bool("other") } == .missingField)
        #expect(Self.refusal { () throws(DataFileFieldRefusal) in try fields.array("other") } == .missingField)
    }

    @Test func `keys are compared byte for byte, not as Unicode text`() throws {
        let fields = try DataFileFields(Self.object)

        #expect(try fields.value("caf\u{E9}") == .null)
        #expect(Self.refusal { () throws(DataFileFieldRefusal) in try fields.value("cafe\u{301}") } == .missingField)
        #expect(Self.refusal { () throws(DataFileFieldRefusal) in try fields.value("Name") } == .missingField)
    }

    @Test func `a field outside the allowed keys is refused, and the allowed keys are compared byte for byte`() throws {
        let fields = try DataFileFields(Self.object)
        let all = ["name", "flag", "list", "count", "caf\u{E9}"]

        #expect(Self.refusal { () throws(DataFileFieldRefusal) in try fields.allow(all) } == nil)
        #expect(Self.refusal { () throws(DataFileFieldRefusal) in try fields.allow(all + ["more"]) } == nil)
        #expect(Self.refusal { () throws(DataFileFieldRefusal) in try fields.allow(Array(all.dropLast())) }
            == .unknownField)
        let decomposed = Array(all.dropLast()) + ["cafe\u{301}"]
        #expect(Self.refusal { () throws(DataFileFieldRefusal) in try fields.allow(decomposed) } == .unknownField)
    }

    @Test func `the refusals are three, by name`() {
        #expect(DataFileFieldRefusal.allCases.map { "\($0)" } == ["unknownField", "missingField", "wrongType"])
    }
}
