// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightActorsCore
import Testing

/// Reads text with the structural pass: the value, or the refusal.
func structure(_ text: String) -> Result<JSONNode, RegistryRefusal> {
    structure(Array(text.utf8))
}

func structure(_ bytes: [UInt8]) -> Result<JSONNode, RegistryRefusal> {
    Result { () throws(RegistryRefusal) -> JSONNode in try StructuralPass.read(bytes) }
}

/// A value the structural pass read, as Foundation's reader gives it, to compare the two.
func foundationValue(_ node: JSONNode) -> NSObject {
    switch node {
    case let .object(members):
        let dictionary = NSMutableDictionary()
        for member in members {
            dictionary[member.key] = foundationValue(member.value)
        }
        return dictionary
    case let .array(elements):
        return NSArray(array: elements.map(foundationValue))
    case let .string(text):
        return NSString(string: text)
    case let .number(text):
        return NSNumber(value: Double(text) ?? .nan)
    case let .bool(flag):
        return NSNumber(value: flag)
    case .null:
        return NSNull()
    }
}

@Suite("The structural pass")
struct StructuralPassTests {
    @Test(arguments: [
        #"{"a":[1,-2,0,3.25,-0.5e-3,6E+2,true,false,null],"b":{"c":"d"}}"#,
        " \t\r\n{ \"a\" : [ ] , \"b\" : { } } \n",
        #""plain text""#,
        #""escapes: \" \\ \/ \b \f \n \r \t \u0041 \u00e9 \u4E2D \ud83d\ude00""#,
        "\"raw: é 中 😀 \u{202E}\"",
        "0",
        "-0",
        "[[[[[[[[1]]]]]]]]",
        #"{"a":{"b":{"c":{"d":{"e":{"f":{"g":{"h":1}}}}}}}}"#,
    ])
    func `strict JSON reads to the value Foundation's reader gives`(_ text: String) throws {
        let node = try structure(text).get()
        let theirs = try JSONSerialization.jsonObject(with: Data(text.utf8), options: .fragmentsAllowed)

        #expect(foundationValue(node).isEqual(theirs))
    }

    @Test func `strings keep their escapes read, and numbers their exact text`() throws {
        let node = try structure(#"{"k\u0065y":["\u00e9","e\u0301",1.50,-0]}"#).get()

        #expect(node == .object([JSONMember(key: "key", value: .array([
            .string("\u{E9}"), .string("e\u{301}"), .number("1.50"), .number("-0"),
        ]))]))
    }

    @Test func `eight levels of nesting read, and a ninth is refused`() {
        for depth in 1 ... 12 {
            let arrays = String(repeating: "[", count: depth) + String(repeating: "]", count: depth)
            let objects = String(repeating: "{\"a\":", count: depth) + "1" + String(repeating: "}", count: depth)
            let mixed = String(repeating: "[{\"a\":", count: depth / 2 + 1) + "1"
                + String(repeating: "}]", count: depth / 2 + 1)
            let expected: RegistryRefusal? = depth <= RegistryLimits.depth ? nil : .nestedTooDeep
            #expect(structure(arrays).failure == expected, "arrays \(depth) deep")
            #expect(structure(objects).failure == expected, "objects \(depth) deep")
            let mixedDepth = (depth / 2 + 1) * 2
            #expect(
                structure(mixed).failure == (mixedDepth <= RegistryLimits.depth ? nil : .nestedTooDeep),
                "mixed \(mixedDepth) deep"
            )
        }
    }

    @Test func `an object that names a key twice is refused, however the key is written`() {
        #expect(structure(#"{"a":1,"a":1}"#).failure == .duplicateKey)
        #expect(structure(#"{"a":1,"a":2}"#).failure == .duplicateKey)
        #expect(structure(#"{"a":1,"b":{"a":1},"a":{}}"#).failure == .duplicateKey)
        #expect(structure(#"{"a":1,"\u0061":1}"#).failure == .duplicateKey)
        #expect(structure(#"[{"a":1},{"a":1}]"#).failure == nil)
        #expect(structure(#"{"a":{"a":{"a":1}}}"#).failure == nil)
    }

    @Test func `keys that are equal only as Unicode are two keys, compared byte for byte`() {
        // Swift's == would call these one key; a reader keyed by bytes calls them two. The registry refuses both
        // anyway, as fields it does not define.
        let text = "{\"caf\u{E9}\":1,\"cafe\u{301}\":2}"

        #expect(structure(text).failure == nil)
        #expect(File.refusal(Array(text.utf8)) != nil)
    }

    @Test func `an object of 32 members reads, and a 33rd member is refused`() {
        func object(_ count: Int) -> String {
            "{" + (0 ..< count).map { "\"k\($0)\":\($0)" }.joined(separator: ",") + "}"
        }

        #expect(structure(object(RegistryLimits.objectMembers)).failure == nil)
        #expect(structure(object(RegistryLimits.objectMembers + 1)).failure == .tooManyMembers)
    }

    @Test func `a string of 256 bytes reads, counted once its escapes are read, and one more is refused`() {
        let limit = RegistryLimits.stringBytes
        #expect(structure("\"" + String(repeating: "a", count: limit) + "\"").failure == nil)
        #expect(structure("\"" + String(repeating: "a", count: limit + 1) + "\"").failure == .textTooLong)
        #expect(structure("\"" + String(repeating: "\\u0041", count: limit) + "\"").failure == nil)
        #expect(structure("\"" + String(repeating: "é", count: limit / 2) + "\"").failure == nil)
        #expect(structure("\"" + String(repeating: "é", count: limit / 2) + "a\"").failure == .textTooLong)
        #expect(structure("{\"" + String(repeating: "k", count: limit + 1) + "\":1}").failure == .textTooLong)
    }

    @Test func `a number of 32 characters reads, and one more is refused`() {
        let limit = RegistryLimits.numberBytes
        #expect(structure(String(repeating: "9", count: limit)).failure == nil)
        #expect(structure(String(repeating: "9", count: limit + 1)).failure == .textTooLong)
    }

    @Test(arguments: [
        "", " ", "{", "}", "[", "]", "[1,]", "{\"a\":1,}", "[,1]", "{,}", "01", "+1", ".5", "1.", "1e", "1e+", "-",
        "--1", "NaN", "Infinity", "'a'", "{'a':1}", "{a:1}", "{\"a\" 1}", "{\"a\":}", "[1 2]", "{} {}", "{}x",
        "[1]]", "tru", "nul", "falsey", "\"a", "\"\\x\"", "\"\\u12\"", "\"\\u12G4\"", "\"\\uD800\"", "\"\\uDC00\"",
        "\"\\uD800\\u0041\"", "\"\\uD800x\"", "\"tab\there\"", "\"line\nfeed\"", "// comment\n1", "/* c */ 1",
        "\u{FEFF}{}", "[1]\u{0}", "\u{A0}1",
    ])
    func `anything but strict JSON is refused`(_ text: String) {
        #expect(structure(text).failure == .notJSON, "\(Array(text.utf8))")
    }

    @Test(arguments: [
        [0xFF], [0x22, 0xC0, 0xAF, 0x22], [0x22, 0xED, 0xA0, 0x80, 0x22], [0x22, 0xE2, 0x82], [0x22, 0x80, 0x22],
        [0x22, 0xF4, 0x90, 0x80, 0x80, 0x22], [0x7B, 0x7D, 0xFE],
    ] as [[UInt8]])
    func `bytes that are not UTF-8 are refused, anywhere`(_ bytes: [UInt8]) {
        #expect(structure(bytes).failure == .notUTF8)
    }
}

extension Result {
    /// The error, or `nil` on success.
    var failure: Failure? {
        if case let .failure(error) = self {
            return error
        }
        return nil
    }
}
