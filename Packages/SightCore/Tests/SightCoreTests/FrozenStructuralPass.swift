// SPDX-License-Identifier: Apache-2.0

import SightCore

// THE FROZEN REFERENCE: the registry's structural pass exactly as it was before it moved to `SightCore` (M2-09),
// copied from `SightActorsCore/StructuralPass.swift` at commit 46dca4d. Only these changed in the copy: the type's
// name; the registry's limits written in as the numbers `RegistryLimits` held then; the seven refusals it could
// throw, as a list of their own with the same names; and the value it builds, `DataFileNode`, which has the same
// cases as the `JSONNode` it built then. Never change it to agree with the reader: `DataFileReaderDifferentialTests`
// holds the reader to it.
//
// It may be deleted once the move has shipped in a release, or once the registry's limits change on purpose, which
// ends the comparison anyway. Delete `DataFileReaderDifferentialTests` with it.

/// The registry's limits as `RegistryLimits` held them when the pass moved.
enum FrozenRegistryLimits {
    static let fileBytes = 262_144
    static let depth = 8
    static let stringBytes = 256
    static let numberBytes = 32
    static let objectMembers = 32

    /// The same five, as the value the reader takes.
    static let asDataFileLimits = DataFileLimits(
        fileBytes: fileBytes,
        depth: depth,
        stringBytes: stringBytes,
        numberBytes: numberBytes,
        objectMembers: objectMembers
    )
}

/// The structural refusals the pass could throw, each named as the `RegistryRefusal` case it threw then.
enum FrozenRefusal: Error, CaseIterable {
    case tooLarge
    case notUTF8
    case notJSON
    case nestedTooDeep
    case duplicateKey
    case tooManyMembers
    case textTooLong
}

/// The pre-move structural pass. See the note at the top of this file.
struct FrozenStructuralPass {
    private struct Container {
        var isObject: Bool
        var members: [DataFileMember] = []
        var elements: [DataFileNode] = []
        var key = ""
    }

    private let bytes: [UInt8]
    private var index = 0
    private var open: [Container] = []
    private var text: [UInt8] = []

    private init(bytes: [UInt8]) {
        self.bytes = bytes
        text.reserveCapacity(FrozenRegistryLimits.stringBytes + 4)
    }

    static func read(_ bytes: [UInt8]) throws(FrozenRefusal) -> DataFileNode {
        guard bytes.count <= FrozenRegistryLimits.fileBytes else { throw .tooLarge }
        guard String(validating: bytes, as: UTF8.self) != nil else { throw .notUTF8 }
        var pass = FrozenStructuralPass(bytes: bytes)
        return try pass.run()
    }

    private enum Step {
        case needValue
        case haveValue(DataFileNode)
    }

    private mutating func run() throws(FrozenRefusal) -> DataFileNode {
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

    private mutating func beginValue() throws(FrozenRefusal) -> Step {
        skipSpace()
        guard index < bytes.count else { throw .notJSON }
        switch bytes[index] {
        case FrozenByte.openBrace:
            return try beginContainer(isObject: true)
        case FrozenByte.openBracket:
            return try beginContainer(isObject: false)
        case FrozenByte.quote:
            return try .haveValue(.string(readString()))
        case FrozenByte.minus, FrozenByte.zero ... FrozenByte.nine:
            return try .haveValue(.number(readNumber()))
        case FrozenByte.letterT:
            try expect(FrozenByte.trueText)
            return .haveValue(.bool(true))
        case FrozenByte.letterF:
            try expect(FrozenByte.falseText)
            return .haveValue(.bool(false))
        case FrozenByte.letterN:
            try expect(FrozenByte.nullText)
            return .haveValue(.null)
        default:
            throw .notJSON
        }
    }

    private mutating func beginContainer(isObject: Bool) throws(FrozenRefusal) -> Step {
        index += 1
        try openContainer(isObject: isObject)
        skipSpace()
        if index < bytes.count, bytes[index] == (isObject ? FrozenByte.closeBrace : FrozenByte.closeBracket) {
            index += 1
            return .haveValue(closeContainer())
        }
        if isObject {
            try readKey()
        }
        return .needValue
    }

    private mutating func place(_ value: DataFileNode) throws(FrozenRefusal) -> Step {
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
        if byte == FrozenByte.comma {
            if isObject {
                skipSpace()
                try readKey()
            }
            return .needValue
        }
        guard byte == (isObject ? FrozenByte.closeBrace : FrozenByte.closeBracket) else { throw .notJSON }
        return .haveValue(closeContainer())
    }

    private mutating func openContainer(isObject: Bool) throws(FrozenRefusal) {
        guard open.count < FrozenRegistryLimits.depth else { throw .nestedTooDeep }
        open.append(Container(isObject: isObject))
    }

    private mutating func closeContainer() -> DataFileNode {
        guard let container = open.popLast() else { return .null }
        return container.isObject ? .object(container.members) : .array(container.elements)
    }

    private mutating func readKey() throws(FrozenRefusal) {
        guard index < bytes.count, bytes[index] == FrozenByte.quote else { throw .notJSON }
        let key = try readString()
        let innermost = open.count - 1
        guard open[innermost].members.count < FrozenRegistryLimits.objectMembers else { throw .tooManyMembers }
        for member in open[innermost].members where member.key.utf8.elementsEqual(key.utf8) {
            throw .duplicateKey
        }
        skipSpace()
        guard index < bytes.count, bytes[index] == FrozenByte.colon else { throw .notJSON }
        index += 1
        open[innermost].key = key
    }

    private mutating func readString() throws(FrozenRefusal) -> String {
        index += 1
        text.removeAll(keepingCapacity: true)
        while true {
            guard index < bytes.count else { throw .notJSON }
            let byte = bytes[index]
            if byte == FrozenByte.quote {
                index += 1
                break
            }
            guard byte >= FrozenByte.space else { throw .notJSON }
            if byte == FrozenByte.backslash {
                try readEscape()
            } else {
                text.append(byte)
                index += 1
            }
            guard text.count <= FrozenRegistryLimits.stringBytes else { throw .textTooLong }
        }
        guard let string = String(validating: text, as: UTF8.self) else { throw .notUTF8 }
        return string
    }

    private mutating func readEscape() throws(FrozenRefusal) {
        guard index + 1 < bytes.count else { throw .notJSON }
        let letter = bytes[index + 1]
        index += 2
        switch letter {
        case FrozenByte.quote, FrozenByte.backslash, FrozenByte.slash: text.append(letter)
        case FrozenByte.letterB: text.append(0x08)
        case FrozenByte.letterF: text.append(0x0C)
        case FrozenByte.letterN: text.append(0x0A)
        case FrozenByte.letterR: text.append(0x0D)
        case FrozenByte.letterT: text.append(0x09)
        case FrozenByte.letterU: try readUnicodeEscape()
        default: throw .notJSON
        }
    }

    private mutating func readUnicodeEscape() throws(FrozenRefusal) {
        var value = try readHex()
        if (0xD800 ... 0xDBFF).contains(value) {
            guard index + 1 < bytes.count, bytes[index] == FrozenByte.backslash,
                  bytes[index + 1] == FrozenByte.letterU
            else {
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

    private mutating func readHex() throws(FrozenRefusal) -> UInt32 {
        guard index + 4 <= bytes.count else { throw .notJSON }
        var value: UInt32 = 0
        for _ in 0 ..< 4 {
            let byte = bytes[index]
            let digit: UInt8
            switch byte {
            case FrozenByte.zero ... FrozenByte.nine: digit = byte - FrozenByte.zero
            case FrozenByte.upperA ... FrozenByte.upperF: digit = byte - FrozenByte.upperA + 10
            case FrozenByte.lowerA ... FrozenByte.letterF: digit = byte - FrozenByte.lowerA + 10
            default: throw .notJSON
            }
            value = value << 4 | UInt32(digit)
            index += 1
        }
        return value
    }

    private mutating func readNumber() throws(FrozenRefusal) -> String {
        let start = index
        if bytes[index] == FrozenByte.minus {
            index += 1
        }
        guard index < bytes.count, FrozenByte.isDigit(bytes[index]) else { throw .notJSON }
        if bytes[index] == FrozenByte.zero {
            index += 1
        } else {
            skipDigits()
        }
        if index < bytes.count, bytes[index] == FrozenByte.dot {
            index += 1
            guard index < bytes.count, FrozenByte.isDigit(bytes[index]) else { throw .notJSON }
            skipDigits()
        }
        if index < bytes.count, bytes[index] == FrozenByte.letterE || bytes[index] == FrozenByte.upperE {
            index += 1
            if index < bytes.count, bytes[index] == FrozenByte.plus || bytes[index] == FrozenByte.minus {
                index += 1
            }
            guard index < bytes.count, FrozenByte.isDigit(bytes[index]) else { throw .notJSON }
            skipDigits()
        }
        guard index - start <= FrozenRegistryLimits.numberBytes else { throw .textTooLong }
        guard let number = String(validating: bytes[start ..< index], as: UTF8.self) else { throw .notJSON }
        return number
    }

    private mutating func skipDigits() {
        while index < bytes.count, FrozenByte.isDigit(bytes[index]) {
            index += 1
        }
    }

    private mutating func expect(_ literal: [UInt8]) throws(FrozenRefusal) {
        guard index + literal.count <= bytes.count, bytes[index ..< index + literal.count].elementsEqual(literal)
        else { throw .notJSON }
        index += literal.count
    }

    private mutating func skipSpace() {
        while index < bytes.count {
            switch bytes[index] {
            case FrozenByte.space, FrozenByte.tab, FrozenByte.lineFeed, FrozenByte.carriageReturn: index += 1
            default: return
            }
        }
    }
}

private enum FrozenByte {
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
