// SPDX-License-Identifier: Apache-2.0

/// The strict reader for data files: reads JSON text strictly, as hostile input, before anything looks at what it
/// means. The reader of each kind of data file calls it with that kind's limits, then reads the fields of the value
/// it gives back.
///
/// It follows RFC 8259 and nothing looser: UTF-8 only, no byte order mark, no comments, no trailing commas, nothing
/// after the one value. It never recurses: open objects and arrays wait on a stack that is refused past
/// `DataFileLimits.depth`. It refuses an object that names a key twice, comparing the keys byte for byte once their
/// escapes are read, because JSON readers differ on which of two equal keys counts. Strings, numbers and objects are
/// bounded too (`DataFileLimits`), so the time and memory it takes grow with the file's size and no faster. It knows
/// nothing of any kind of file.
public struct DataFileReader {
    /// One object or array that has been opened and not yet closed.
    private struct Container {
        var isObject: Bool
        var members: [DataFileMember] = []
        var elements: [DataFileNode] = []
        /// The key whose value is being read, in an object.
        var key = ""
    }

    private let bytes: [UInt8]
    private let limits: DataFileLimits
    private var index = 0
    private var open: [Container] = []
    /// The bytes of the string being read, kept between strings so that they reuse one buffer.
    private var text: [UInt8] = []

    private init(bytes: [UInt8], limits: DataFileLimits) {
        self.bytes = bytes
        self.limits = limits
        // A string grows at most four bytes past the limit before it is refused, and never past the file.
        text.reserveCapacity(max(0, min(limits.stringBytes, bytes.count)) + 4)
    }

    /// The one JSON value in `bytes`, or the first reason it was refused.
    public static func read(_ bytes: [UInt8], limits: DataFileLimits) throws(DataFileRefusal) -> DataFileNode {
        guard bytes.count <= limits.fileBytes else { throw .tooLarge }
        guard String(validating: bytes, as: UTF8.self) != nil else { throw .notUTF8 }
        var reader = DataFileReader(bytes: bytes, limits: limits)
        return try reader.run()
    }

    private enum Step {
        /// A value starts here.
        case needValue
        /// A value is complete and goes to the innermost open container, or is the whole file.
        case haveValue(DataFileNode)
    }

    private mutating func run() throws(DataFileRefusal) -> DataFileNode {
        var step = Step.needValue
        while true {
            switch step {
            case .needValue:
                step = try beginValue()
            case let .haveValue(value):
                guard !open.isEmpty else {
                    skipSpace()
                    guard index == bytes.count else { throw .notJSON }
                    return value
                }
                step = try place(value)
            }
        }
    }

    /// Reads a value that starts here: a whole scalar, or the opening of an object or array.
    private mutating func beginValue() throws(DataFileRefusal) -> Step {
        skipSpace()
        guard index < bytes.count else { throw .notJSON }
        switch bytes[index] {
        case Byte.openBrace:
            return try beginContainer(isObject: true)
        case Byte.openBracket:
            return try beginContainer(isObject: false)
        case Byte.quote:
            return try .haveValue(.string(readString()))
        case Byte.minus, Byte.zero ... Byte.nine:
            return try .haveValue(.number(readNumber()))
        case Byte.letterT:
            try expect(Byte.trueText)
            return .haveValue(.bool(true))
        case Byte.letterF:
            try expect(Byte.falseText)
            return .haveValue(.bool(false))
        case Byte.letterN:
            try expect(Byte.nullText)
            return .haveValue(.null)
        default:
            throw .notJSON
        }
    }

    /// Opens an object or array at its first byte here. An empty one is complete at once; an object's first key is
    /// read with it.
    private mutating func beginContainer(isObject: Bool) throws(DataFileRefusal) -> Step {
        index += 1
        try openContainer(isObject: isObject)
        skipSpace()
        if index < bytes.count, bytes[index] == (isObject ? Byte.closeBrace : Byte.closeBracket) {
            index += 1
            return .haveValue(closeContainer())
        }
        if isObject {
            try readKey()
        }
        return .needValue
    }

    /// Puts a complete value in the innermost open container, then reads what follows it: a comma, or the close.
    private mutating func place(_ value: DataFileNode) throws(DataFileRefusal) -> Step {
        let innermost = open.count - 1
        let isObject = open[innermost].isObject
        if isObject {
            open[innermost].members.append(DataFileMember(key: open[innermost].key, value: value))
        } else {
            open[innermost].elements.append(value)
        }
        skipSpace()
        guard index < bytes.count else { throw .notJSON }
        let byte = bytes[index]
        index += 1
        if byte == Byte.comma {
            if isObject {
                skipSpace()
                try readKey()
            }
            return .needValue
        }
        guard byte == (isObject ? Byte.closeBrace : Byte.closeBracket) else { throw .notJSON }
        return .haveValue(closeContainer())
    }

    private mutating func openContainer(isObject: Bool) throws(DataFileRefusal) {
        guard open.count < limits.depth else { throw .nestedTooDeep }
        open.append(Container(isObject: isObject))
    }

    private mutating func closeContainer() -> DataFileNode {
        guard let container = open.popLast() else { return .null }
        return container.isObject ? .object(container.members) : .array(container.elements)
    }

    /// Reads a member's key and the colon after it, refusing a key the innermost object already has.
    private mutating func readKey() throws(DataFileRefusal) {
        guard index < bytes.count, bytes[index] == Byte.quote else { throw .notJSON }
        let key = try readString()
        let innermost = open.count - 1
        guard open[innermost].members.count < limits.objectMembers else { throw .tooManyMembers }
        for member in open[innermost].members where member.key.utf8.elementsEqual(key.utf8) {
            throw .duplicateKey
        }
        skipSpace()
        guard index < bytes.count, bytes[index] == Byte.colon else { throw .notJSON }
        index += 1
        open[innermost].key = key
    }

    /// Reads a string that starts at the quote here, with its escapes read.
    private mutating func readString() throws(DataFileRefusal) -> String {
        index += 1
        text.removeAll(keepingCapacity: true)
        let longest = limits.stringBytes
        while true {
            guard index < bytes.count else { throw .notJSON }
            let byte = bytes[index]
            if byte == Byte.quote {
                index += 1
                break
            }
            guard byte >= Byte.space else { throw .notJSON }
            if byte == Byte.backslash {
                try readEscape()
            } else {
                text.append(byte)
                index += 1
            }
            guard text.count <= longest else { throw .textTooLong }
        }
        guard let string = String(validating: text, as: UTF8.self) else { throw .notUTF8 }
        return string
    }

    /// Reads one escape at the backslash here and adds what it stands for to `text`.
    private mutating func readEscape() throws(DataFileRefusal) {
        guard index + 1 < bytes.count else { throw .notJSON }
        let letter = bytes[index + 1]
        index += 2
        switch letter {
        case Byte.quote, Byte.backslash, Byte.slash: text.append(letter)
        case Byte.letterB: text.append(0x08)
        case Byte.letterF: text.append(0x0C)
        case Byte.letterN: text.append(0x0A)
        case Byte.letterR: text.append(0x0D)
        case Byte.letterT: text.append(0x09)
        case Byte.letterU: try readUnicodeEscape()
        default: throw .notJSON
        }
    }

    /// Reads the digits of a `\u` escape here, and the low surrogate that must follow a high one, and adds the
    /// character to `text`. A surrogate on its own is refused.
    private mutating func readUnicodeEscape() throws(DataFileRefusal) {
        var value = try readHex()
        if (0xD800 ... 0xDBFF).contains(value) {
            guard index + 1 < bytes.count, bytes[index] == Byte.backslash, bytes[index + 1] == Byte.letterU else {
                throw .notJSON
            }
            index += 2
            let low = try readHex()
            guard (0xDC00 ... 0xDFFF).contains(low) else { throw .notJSON }
            value = 0x10000 + ((value - 0xD800) << 10) + (low - 0xDC00)
        }
        guard let scalar = Unicode.Scalar(value), let encoded = UTF8.encode(scalar) else { throw .notJSON }
        text.append(contentsOf: encoded)
    }

    /// Reads the four hexadecimal digits of a `\u` escape.
    private mutating func readHex() throws(DataFileRefusal) -> UInt32 {
        guard index + 4 <= bytes.count else { throw .notJSON }
        var value: UInt32 = 0
        for _ in 0 ..< 4 {
            let byte = bytes[index]
            let digit: UInt8
            switch byte {
            case Byte.zero ... Byte.nine: digit = byte - Byte.zero
            case Byte.upperA ... Byte.upperF: digit = byte - Byte.upperA + 10
            case Byte.lowerA ... Byte.letterF: digit = byte - Byte.lowerA + 10
            default: throw .notJSON
            }
            value = value << 4 | UInt32(digit)
            index += 1
        }
        return value
    }

    /// Reads a number here and keeps its exact text: `-`, then `0` or a digit 1 to 9 and more digits, then an
    /// optional fraction and exponent.
    private mutating func readNumber() throws(DataFileRefusal) -> String {
        let start = index
        if bytes[index] == Byte.minus {
            index += 1
        }
        guard index < bytes.count, Byte.isDigit(bytes[index]) else { throw .notJSON }
        if bytes[index] == Byte.zero {
            index += 1
        } else {
            skipDigits()
        }
        if index < bytes.count, bytes[index] == Byte.dot {
            index += 1
            guard index < bytes.count, Byte.isDigit(bytes[index]) else { throw .notJSON }
            skipDigits()
        }
        if index < bytes.count, bytes[index] == Byte.letterE || bytes[index] == Byte.upperE {
            index += 1
            if index < bytes.count, bytes[index] == Byte.plus || bytes[index] == Byte.minus {
                index += 1
            }
            guard index < bytes.count, Byte.isDigit(bytes[index]) else { throw .notJSON }
            skipDigits()
        }
        guard index - start <= limits.numberBytes else { throw .textTooLong }
        guard let number = String(validating: bytes[start ..< index], as: UTF8.self) else { throw .notJSON }
        return number
    }

    private mutating func skipDigits() {
        while index < bytes.count, Byte.isDigit(bytes[index]) {
            index += 1
        }
    }

    /// Reads the literal `true`, `false` or `null` here.
    private mutating func expect(_ literal: [UInt8]) throws(DataFileRefusal) {
        guard index + literal.count <= bytes.count, bytes[index ..< index + literal.count].elementsEqual(literal)
        else { throw .notJSON }
        index += literal.count
    }

    /// Skips the four characters JSON counts as space: space, tab, line feed and carriage return.
    private mutating func skipSpace() {
        while index < bytes.count {
            switch bytes[index] {
            case Byte.space, Byte.tab, Byte.lineFeed, Byte.carriageReturn: index += 1
            default: return
            }
        }
    }
}

/// The bytes the strict reader looks for.
private enum Byte {
    static let tab = UInt8(ascii: "\t")
    static let lineFeed = UInt8(ascii: "\n")
    static let carriageReturn = UInt8(ascii: "\r")
    static let space = UInt8(ascii: " ")
    static let quote = UInt8(ascii: "\"")
    static let plus = UInt8(ascii: "+")
    static let comma = UInt8(ascii: ",")
    static let minus = UInt8(ascii: "-")
    static let dot = UInt8(ascii: ".")
    static let slash = UInt8(ascii: "/")
    static let zero = UInt8(ascii: "0")
    static let nine = UInt8(ascii: "9")
    static let colon = UInt8(ascii: ":")
    static let upperA = UInt8(ascii: "A")
    static let upperE = UInt8(ascii: "E")
    static let upperF = UInt8(ascii: "F")
    static let openBracket = UInt8(ascii: "[")
    static let backslash = UInt8(ascii: "\\")
    static let closeBracket = UInt8(ascii: "]")
    static let lowerA = UInt8(ascii: "a")
    static let letterB = UInt8(ascii: "b")
    static let letterE = UInt8(ascii: "e")
    static let letterF = UInt8(ascii: "f")
    static let letterN = UInt8(ascii: "n")
    static let letterR = UInt8(ascii: "r")
    static let letterT = UInt8(ascii: "t")
    static let letterU = UInt8(ascii: "u")
    static let openBrace = UInt8(ascii: "{")
    static let closeBrace = UInt8(ascii: "}")

    static let trueText = Array("true".utf8)
    static let falseText = Array("false".utf8)
    static let nullText = Array("null".utf8)

    static func isDigit(_ byte: UInt8) -> Bool {
        (zero ... nine).contains(byte)
    }
}
