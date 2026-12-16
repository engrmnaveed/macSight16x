// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import Testing

/// What the strict reader gives for some bytes under some limits: the value, or the refusal.
func readDataFile(_ bytes: [UInt8], _ limits: DataFileLimits) -> Result<DataFileNode, DataFileRefusal> {
    Result { () throws(DataFileRefusal) -> DataFileNode in try DataFileReader.read(bytes, limits: limits) }
}

func readDataFile(_ text: String, _ limits: DataFileLimits) -> Result<DataFileNode, DataFileRefusal> {
    readDataFile(Array(text.utf8), limits)
}

extension Result {
    /// The error, or `nil` on success.
    var refusal: Failure? {
        if case let .failure(error) = self {
            return error
        }
        return nil
    }
}

/// Limits for the tests, named so a failure says which.
struct NamedLimits: Sendable, CustomTestStringConvertible {
    var name: String
    var limits: DataFileLimits

    var testDescription: String {
        name
    }

    /// Small enough that each is reached in a few bytes.
    static let small = NamedLimits(
        name: "small",
        limits: DataFileLimits(fileBytes: 64, depth: 3, stringBytes: 8, numberBytes: 6, objectMembers: 3)
    )

    /// The numbers the agent registry uses (`RegistryLimits` in SightActors).
    static let registry = NamedLimits(name: "the registry's", limits: FrozenRegistryLimits.asDataFileLimits)

    /// Each a different number from the others' and from the registry's, so a limit read from the wrong field shows.
    static let other = NamedLimits(
        name: "other",
        limits: DataFileLimits(fileBytes: 1_048_576, depth: 5, stringBytes: 100, numberBytes: 12, objectMembers: 7)
    )

    static let all = [small, registry, other]
}

/// Values that make no limit matter, for tests of what JSON the reader accepts.
let roomyLimits = DataFileLimits(
    fileBytes: 1_048_576,
    depth: DataFileLimits.maximumDepth,
    stringBytes: 65536,
    numberBytes: 1024,
    objectMembers: DataFileLimits.maximumObjectMembers
)

/// A value as Foundation's reader gives it, to compare the two readers.
func foundationValue(_ node: DataFileNode) -> NSObject {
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

@Suite("The strict reader for data files")
struct DataFileReaderTests {
    @Test(arguments: [
        #"{"a":[1,-2,0,3.25,-0.5e-3,6E+2,true,false,null],"b":{"c":"d"}}"#,
        " \t\r\n{ \"a\" : [ ] , \"b\" : { } } \n",
        #""plain text""#,
        #""escapes: \" \\ \/ \b \f \n \r \t \u0041 \u00e9 \u4E2D \ud83d\ude00""#,
        "\"raw: é 中 😀 \u{202E}\"",
        "0",
        "-0",
        "[[[[[[[[1]]]]]]]]",
    ])
    func `strict JSON reads to the value Foundation's reader gives`(_ text: String) throws {
        let node = try readDataFile(text, roomyLimits).get()
        let theirs = try JSONSerialization.jsonObject(with: Data(text.utf8), options: .fragmentsAllowed)

        #expect(foundationValue(node).isEqual(theirs))
    }

    @Test func `strings keep their escapes read, numbers their exact text, and members their order`() throws {
        let node = try readDataFile(#"{"k\u0065y":["\u00e9","e\u0301",1.50,-0],"a":null}"#, roomyLimits).get()

        #expect(node == .object([
            DataFileMember(key: "key", value: .array([
                .string("\u{E9}"), .string("e\u{301}"), .number("1.50"), .number("-0"),
            ])),
            DataFileMember(key: "a", value: .null),
        ]))
    }

    @Test(arguments: NamedLimits.all)
    func `a file of the limit's size reads, and one byte more is refused before anything is read`(
        _ named: NamedLimits
    ) {
        let size = named.limits.fileBytes
        let atLimit = Array("[".utf8) + [UInt8](repeating: UInt8(ascii: " "), count: size - 2) + Array("]".utf8)

        #expect(readDataFile(atLimit, named.limits).refusal == nil)
        #expect(readDataFile(atLimit + [UInt8(ascii: " ")], named.limits).refusal == .tooLarge)
        // The size comes first: bytes that are not UTF-8, or not JSON, are too large before they are anything else.
        #expect(readDataFile([UInt8](repeating: 0xFF, count: size + 1), named.limits).refusal == .tooLarge)
        #expect(readDataFile([UInt8](repeating: UInt8(ascii: "["), count: size + 1), named.limits).refusal == .tooLarge)
    }

    @Test(arguments: NamedLimits.all)
    func `nesting to the limit reads, and one level more is refused`(_ named: NamedLimits) {
        let limit = named.limits.depth
        let limits = roomy(except: .depth, from: named.limits)
        for depth in max(1, limit - 1) ... limit + 2 {
            let arrays = String(repeating: "[", count: depth) + String(repeating: "]", count: depth)
            let objects = String(repeating: "{\"a\":", count: depth) + "1" + String(repeating: "}", count: depth)
            let mixed = (0 ..< depth).map { $0.isMultiple(of: 2) ? "[" : "{\"a\":" }.joined() + "0"
                + (0 ..< depth).reversed().map { $0.isMultiple(of: 2) ? "]" : "}" }.joined()
            let expected: DataFileRefusal? = depth <= limit ? nil : .nestedTooDeep
            #expect(readDataFile(arrays, limits).refusal == expected, "arrays \(depth) deep")
            #expect(readDataFile(objects, limits).refusal == expected, "objects \(depth) deep")
            #expect(readDataFile(mixed, limits).refusal == expected, "mixed \(depth) deep")
        }
        // Siblings do not add up: many containers side by side, each at the limit, read.
        let atLimit = String(repeating: "[", count: limit) + String(repeating: "]", count: limit)
        let siblings = "[" + Array(repeating: String(atLimit.dropFirst().dropLast()), count: 5)
            .joined(separator: ",") + "]"
        #expect(readDataFile(siblings, limits).refusal == nil)
    }

    @Test(arguments: NamedLimits.all)
    func `a string at the limit reads, counted once its escapes are read, and one byte more is refused`(
        _ named: NamedLimits
    ) {
        let limit = named.limits.stringBytes
        let limits = roomy(except: .stringBytes, from: named.limits)
        #expect(readDataFile("\"" + String(repeating: "a", count: limit) + "\"", limits).refusal == nil)
        #expect(readDataFile("\"" + String(repeating: "a", count: limit + 1) + "\"", limits).refusal == .textTooLong)
        // An escape counts as the bytes it stands for, not the bytes that write it.
        #expect(readDataFile("\"" + String(repeating: "\\u0041", count: limit) + "\"", limits).refusal == nil)
        #expect(
            readDataFile("\"" + String(repeating: "\\n", count: limit + 1) + "\"", limits).refusal == .textTooLong
        )
        // A character counts as its UTF-8 bytes.
        let half = String(repeating: "é", count: limit / 2) + (limit.isMultiple(of: 2) ? "" : "a")
        #expect(readDataFile("\"" + half + "\"", limits).refusal == nil)
        #expect(readDataFile("\"" + half + "a\"", limits).refusal == .textTooLong)
        // A key is a string too.
        let key = String(repeating: "k", count: limit)
        #expect(readDataFile("{\"" + key + "\":1}", limits).refusal == nil)
        #expect(readDataFile("{\"" + key + "k\":1}", limits).refusal == .textTooLong)
    }

    @Test(arguments: NamedLimits.all)
    func `a number at the limit reads, every character counted, and one more is refused`(_ named: NamedLimits) {
        let limit = named.limits.numberBytes
        let limits = roomy(except: .numberBytes, from: named.limits)
        #expect(readDataFile(String(repeating: "9", count: limit), limits).refusal == nil)
        #expect(readDataFile(String(repeating: "9", count: limit + 1), limits).refusal == .textTooLong)
        // The sign, the point and the exponent count as characters.
        let signed = "-1." + String(repeating: "5", count: limit - 5) + "e2"
        #expect(signed.utf8.count == limit)
        #expect(readDataFile(signed, limits).refusal == nil)
        #expect(readDataFile("[" + signed.replacingOccurrences(of: "e2", with: "e+2") + "]", limits)
            .refusal == .textTooLong)
    }

    @Test(arguments: NamedLimits.all)
    func `an object of the limit's members reads, and one member more is refused`(_ named: NamedLimits) {
        let limit = named.limits.objectMembers
        let limits = roomy(except: .objectMembers, from: named.limits)
        func object(_ count: Int) -> String {
            "{" + (0 ..< count).map { "\"k\($0)\":\($0)" }.joined(separator: ",") + "}"
        }

        #expect(readDataFile(object(limit), limits).refusal == nil)
        #expect(readDataFile(object(limit + 1), limits).refusal == .tooManyMembers)
        // The limit is for each object, not the file, and an array's elements are not members.
        #expect(readDataFile("[" + Array(repeating: object(limit), count: 3).joined(separator: ",") + "]", limits)
            .refusal == nil)
        #expect(readDataFile("[" + (0 ... limit * 2).map(String.init).joined(separator: ",") + "]", limits)
            .refusal == nil)
    }

    @Test func `limits of zero or below refuse what they bound, and the largest stop at the maximums`() throws {
        let zero = DataFileLimits(fileBytes: 0, depth: 0, stringBytes: 0, numberBytes: 0, objectMembers: 0)
        #expect(readDataFile([], zero).refusal == .notJSON)
        #expect(readDataFile(" ", zero).refusal == .tooLarge)
        #expect(readDataFile("[]", roomy(except: .depth, from: zero)).refusal == .nestedTooDeep)
        #expect(readDataFile("true", roomy(except: .depth, from: zero)).refusal == nil)
        #expect(readDataFile("\"\"", roomy(except: .stringBytes, from: zero)).refusal == nil)
        #expect(readDataFile("{\"\":[]}", roomy(except: .stringBytes, from: zero)).refusal == nil)
        #expect(readDataFile("\"a\"", roomy(except: .stringBytes, from: zero)).refusal == .textTooLong)
        #expect(readDataFile("1", roomy(except: .numberBytes, from: zero)).refusal == .textTooLong)
        #expect(readDataFile("{}", roomy(except: .objectMembers, from: zero)).refusal == nil)
        #expect(readDataFile("{\"a\":1}", roomy(except: .objectMembers, from: zero)).refusal == .tooManyMembers)

        // A limit below zero is held to zero.
        let negative = DataFileLimits(fileBytes: -1, depth: -1, stringBytes: -1, numberBytes: -1, objectMembers: -1)
        #expect(negative == zero)
        #expect(readDataFile([], negative).refusal == .notJSON)
        #expect(readDataFile(" ", negative).refusal == .tooLarge)
        #expect(readDataFile("[]", roomy(except: .depth, from: negative)).refusal == .nestedTooDeep)
        #expect(readDataFile("\"\"", roomy(except: .stringBytes, from: negative)).refusal == nil)
        #expect(readDataFile("\"a\"", roomy(except: .stringBytes, from: negative)).refusal == .textTooLong)
        #expect(readDataFile("0", roomy(except: .numberBytes, from: negative)).refusal == .textTooLong)
        #expect(readDataFile("{}", roomy(except: .objectMembers, from: negative)).refusal == nil)

        // The largest a caller can ask for reads a plain value. Depth and members are held to their maximums, which
        // `DataFileLimitsTests` reads at and one past.
        #expect(try readDataFile(#"{"a":["b",1,true]}"#, largestLimits).get() == .object([
            DataFileMember(key: "a", value: .array([.string("b"), .number("1"), .bool(true)])),
        ]))
        #expect(readDataFile(nesting(DataFileLimits.maximumDepth + 1), largestLimits).refusal == .nestedTooDeep)
    }

    @Test func `an object that names a key twice is refused, however the key is written, compared byte for byte`() {
        #expect(readDataFile(#"{"a":1,"a":1}"#, roomyLimits).refusal == .duplicateKey)
        #expect(readDataFile(#"{"a":1,"b":{"a":1},"a":{}}"#, roomyLimits).refusal == .duplicateKey)
        #expect(readDataFile(#"{"a":1,"\u0061":1}"#, roomyLimits).refusal == .duplicateKey)
        #expect(readDataFile(#"[{"a":1},{"a":1}]"#, roomyLimits).refusal == nil)
        #expect(readDataFile(#"{"a":{"a":{"a":1}}}"#, roomyLimits).refusal == nil)
        // Equal only as Unicode is two keys.
        #expect(readDataFile("{\"caf\u{E9}\":1,\"cafe\u{301}\":2}", roomyLimits).refusal == nil)
    }

    /// One input for each structural refusal, under the small limits.
    static let refusals: [(DataFileRefusal, [UInt8])] = [
        (.tooLarge, Array(String(repeating: " ", count: 65).utf8)),
        (.notUTF8, [0x22, 0xC0, 0xAF, 0x22]),
        (.notJSON, Array("[1,]".utf8)),
        (.nestedTooDeep, Array("[[[[]]]]".utf8)),
        (.duplicateKey, Array(#"{"a":1,"a":2}"#.utf8)),
        (.tooManyMembers, Array(#"{"a":1,"b":2,"c":3,"d":4}"#.utf8)),
        (.textTooLong, Array(#""abcdefghi""#.utf8)),
    ]

    @Test func `each of the seven structural refusals has an input that gets it, and no other refusal exists`() {
        #expect(Set(Self.refusals.map(\.0)) == Set(DataFileRefusal.allCases))
        #expect(DataFileRefusal.allCases.count == 7)
        for (expected, bytes) in Self.refusals {
            #expect(readDataFile(bytes, NamedLimits.small.limits).refusal == expected, "\(expected)")
        }
    }

    @Test(arguments: [
        "", " ", "{", "}", "[", "]", "[1,]", "{\"a\":1,}", "[,1]", "{,}", "01", "+1", ".5", "1.", "1e", "1e+", "-",
        "--1", "NaN", "Infinity", "'a'", "{'a':1}", "{a:1}", "{\"a\" 1}", "{\"a\":}", "[1 2]", "{} {}", "{}x",
        "[1]]", "tru", "nul", "falsey", "\"a", "\"\\x\"", "\"\\u12\"", "\"\\u12G4\"", "\"\\uD800\"", "\"\\uDC00\"",
        "\"\\uD800\\u0041\"", "\"\\uD800x\"", "\"tab\there\"", "\"line\nfeed\"", "// comment\n1", "/* c */ 1",
        "\u{FEFF}{}", "[1]\u{0}", "\u{A0}1", "\u{0B}1", "\u{0C}1", "[1,\u{0C}2]", "trux", "nulL", "fals3", "[tRue]",
    ])
    func `anything but strict JSON is refused`(_ text: String) {
        #expect(readDataFile(text, roomyLimits).refusal == .notJSON, "\(Array(text.utf8))")
    }

    @Test(arguments: [
        [0xFF], [0x22, 0xC0, 0xAF, 0x22], [0x22, 0xED, 0xA0, 0x80, 0x22], [0x22, 0xE2, 0x82], [0x22, 0x80, 0x22],
        [0x22, 0xF4, 0x90, 0x80, 0x80, 0x22], [0x7B, 0x7D, 0xFE],
    ] as [[UInt8]])
    func `bytes that are not UTF-8 are refused, anywhere, before the JSON is read`(_ bytes: [UInt8]) {
        #expect(readDataFile(bytes, roomyLimits).refusal == .notUTF8)
    }

    @Test func `the first refusal in the file is the one given`() {
        // A string too long, then a key named twice: the string comes first.
        #expect(readDataFile(#"{"a":"abcdefghi","a":1}"#, NamedLimits.small.limits).refusal == .textTooLong)
        #expect(readDataFile(#"{"a":1,"a":"abcdefghi"}"#, NamedLimits.small.limits).refusal == .duplicateKey)
        // Too many members is found at the key that is one too many, before that key's value.
        #expect(readDataFile(#"{"a":1,"b":2,"c":3,"d":[[[[]]]]}"#, NamedLimits.small.limits)
            .refusal == .tooManyMembers)
        #expect(readDataFile(#"{"a":1,"b":2,"c":[[[[]]]],"d":4}"#, NamedLimits.small.limits)
            .refusal == .nestedTooDeep)
        // A key one past the member limit is too many even when it also repeats a key: the count comes first.
        #expect(readDataFile(#"{"a":1,"b":2,"c":3,"a":4}"#, NamedLimits.small.limits).refusal == .tooManyMembers)
        #expect(readDataFile(#"{"a":1,"b":2,"a":3}"#, NamedLimits.small.limits).refusal == .duplicateKey)
        let registry = NamedLimits.registry.limits
        #expect(readDataFile(members(registry.objectMembers).dropLast() + Array(#","k0":0}"#.utf8), registry)
            .refusal == .tooManyMembers)
    }

    /// A JSON string holding these UTF-16 code units, each written as a backslash, `u` and four hex digits.
    static func escaped(_ units: [UInt16], uppercase: Bool = true) -> String {
        let digits = units.map { unit in
            let hex = String(unit, radix: 16, uppercase: uppercase)
            return "\\" + "u" + String(repeating: "0", count: 4 - hex.count) + hex
        }
        return "\"" + digits.joined() + "\""
    }

    /// Pairs at each edge of the high and the low surrogate ranges, and the characters they make.
    static let surrogatePairs: [([UInt16], UInt32)] = [
        ([0xD800, 0xDC00], 0x10000),
        ([0xD800, 0xDFFF], 0x103FF),
        ([0xDBFF, 0xDC00], 0x10FC00),
        ([0xDBFF, 0xDFFF], 0x10FFFF),
    ]

    @Test func `a surrogate pair reads at each edge of both ranges, and nothing just outside them pairs`() throws {
        for (units, value) in Self.surrogatePairs {
            let character = try #require(Unicode.Scalar(value))
            for uppercase in [true, false] {
                let text = Self.escaped(units, uppercase: uppercase)
                #expect(text.utf8.count == 14 && text.utf8.allSatisfy { $0 < 0x80 }, "\(text)")
                let node = try readDataFile(text, roomyLimits).get()
                guard case let .string(read) = node else {
                    Issue.record("\(text) did not read as a string")
                    continue
                }
                #expect(Array(read.unicodeScalars) == [character], "\(text)")
            }
        }
        // Just outside: a low surrogate first; a high one followed by another high one, by U+E000 (one past the low
        // range) or by nothing; and a low one on its own.
        let outside: [[UInt16]] = [[0xDC00, 0xDC00], [0xD800, 0xDBFF], [0xD800, 0xE000], [0xDBFF, 0xE000], [0xDFFF]]
        for units in outside {
            #expect(readDataFile(Self.escaped(units), roomyLimits).refusal == .notJSON, "\(Self.escaped(units))")
        }
    }

    @Test func `a refusal says nothing that came from the file`() {
        for refusal in DataFileRefusal.allCases {
            #expect([
                "tooLarge",
                "notUTF8",
                "notJSON",
                "nestedTooDeep",
                "duplicateKey",
                "tooManyMembers",
                "textTooLong",
            ].contains("\(refusal)"))
        }
    }

    @Test func `inputs made to be expensive are refused quickly, without recursion`() {
        let limits = NamedLimits.registry.limits
        let inputs: [String: (bytes: [UInt8], refusal: DataFileRefusal)] = [
            "10 MB": ([UInt8](repeating: UInt8(ascii: "["), count: 10_000_000), .tooLarge),
            "300,000 bytes of [": (Array(String(repeating: "[", count: 300_000).utf8), .tooLarge),
            "arrays 100,000 deep": (Array(String(repeating: "[", count: 100_000).utf8), .nestedTooDeep),
            "one long string": (Array(("\"" + String(repeating: "a", count: 200_000) + "\"").utf8), .textTooLong),
            "one long number": (Array(String(repeating: "7", count: 200_000).utf8), .textTooLong),
            "many members": (
                Array(("{" + (0 ..< 20000).map { "\"k\($0)\":0" }.joined(separator: ",") + "}").utf8),
                .tooManyMembers
            ),
        ]
        for (name, (bytes, expected)) in inputs {
            var refusal: DataFileRefusal?
            // Processor time, not the wall clock: on a busy machine a read waits, and waiting is not its cost (M0-23).
            let took = processorTime {
                refusal = readDataFile(bytes, limits).refusal
            }
            #expect(refusal == expected, "\(name)")
            #expect(took < .milliseconds(500), "\(name): \(took)")
        }
    }
}

/// One of the five limits.
enum Limit {
    case fileBytes, depth, stringBytes, numberBytes, objectMembers
}

/// `roomyLimits`, but for one limit, taken from `limits`, so that only that one can be reached.
func roomy(except limit: Limit, from limits: DataFileLimits) -> DataFileLimits {
    DataFileLimits(
        fileBytes: limit == .fileBytes ? limits.fileBytes : roomyLimits.fileBytes,
        depth: limit == .depth ? limits.depth : roomyLimits.depth,
        stringBytes: limit == .stringBytes ? limits.stringBytes : roomyLimits.stringBytes,
        numberBytes: limit == .numberBytes ? limits.numberBytes : roomyLimits.numberBytes,
        objectMembers: limit == .objectMembers ? limits.objectMembers : roomyLimits.objectMembers
    )
}
