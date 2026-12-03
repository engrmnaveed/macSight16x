// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
import IOKit

// UNDOCUMENTED INTERFACE. MEASUREMENT ONLY. READ-ONLY.
//
// The System Management Controller is reached through a user client of the `AppleSMC` IOKit
// service. Opening a service and calling a struct method are documented IOKit calls; what the
// AppleSMC user client expects is not. The 80-byte parameter block, the selector (2) and the
// command codes (5 read, 8 key at index, 9 key info) are in no Apple header. They are widely
// described in public, for example by the MIT-licensed Stats and SMCKit projects; this file
// was written for the spike without copying any project's source, and the layout is confirmed
// only by behavior (the kernel rejects any other size). Four-character key names and their
// meanings (T… temperature, F… fan, P… power, V… voltage, I… current) are a community
// convention, not Apple's.
//
// The probe only ever reads. There is no write command in this file, and `Command` below is
// the complete list of what it can send. Nothing here may go into the product unless the
// project owner agrees to adopt an undocumented interface.

/// A connection to the SMC that can read keys and nothing else.
struct SMCReader {
    /// The complete set of commands the probe sends. All of them read.
    private enum Command: UInt8 {
        case readKey = 5
        case keyAtIndex = 8
        case keyInfo = 9
    }

    struct KeyInfo {
        let size: UInt32
        let type: UInt32
    }

    private static let selector: UInt32 = 2
    private static let blockSize = 80
    // Offsets inside the parameter block.
    private static let keyOffset = 0
    private static let infoSizeOffset = 28
    private static let infoTypeOffset = 32
    private static let resultOffset = 40
    private static let commandOffset = 42
    private static let data32Offset = 44
    private static let bytesOffset = 48

    private let connection: io_connect_t

    /// Opens the AppleSMC user client. Returns the reader or the IOKit status that refused it.
    static func open() -> Result<SMCReader, SMCError> {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else { return .failure(.noService) }
        defer { IOObjectRelease(service) }
        var connection: io_connect_t = 0
        let status = IOServiceOpen(service, mach_task_self_, 0, &connection)
        guard status == KERN_SUCCESS else { return .failure(.openFailed(status)) }
        return .success(SMCReader(connection: connection))
    }

    private func call(_ command: Command, key: UInt32, data32: UInt32 = 0, size: UInt32 = 0) -> [UInt8]? {
        var input = [UInt8](repeating: 0, count: Self.blockSize)
        Self.store(key, into: &input, at: Self.keyOffset)
        Self.store(size, into: &input, at: Self.infoSizeOffset)
        input[Self.commandOffset] = command.rawValue
        Self.store(data32, into: &input, at: Self.data32Offset)
        var output = [UInt8](repeating: 0, count: Self.blockSize)
        var outputSize = Self.blockSize
        let status = input.withUnsafeBytes { inputBytes in
            output.withUnsafeMutableBytes { outputBytes in
                IOConnectCallStructMethod(
                    connection, Self.selector,
                    inputBytes.baseAddress, Self.blockSize,
                    outputBytes.baseAddress, &outputSize
                )
            }
        }
        guard status == KERN_SUCCESS, output[Self.resultOffset] == 0 else { return nil }
        return output
    }

    func keyCount() -> Int? {
        guard let info = keyInfo(SMCKey.code("#KEY")), let bytes = read(SMCKey.code("#KEY"), info: info),
              bytes.count >= 4 else { return nil }
        return Int(bytes[0]) << 24 | Int(bytes[1]) << 16 | Int(bytes[2]) << 8 | Int(bytes[3])
    }

    func key(at index: Int) -> UInt32? {
        guard let output = call(.keyAtIndex, key: 0, data32: UInt32(index)) else { return nil }
        return Self.load(output, at: Self.keyOffset)
    }

    func keyInfo(_ key: UInt32) -> KeyInfo? {
        guard let output = call(.keyInfo, key: key) else { return nil }
        return KeyInfo(size: Self.load(output, at: Self.infoSizeOffset), type: Self.load(output, at: Self.infoTypeOffset))
    }

    func read(_ key: UInt32, info: KeyInfo) -> [UInt8]? {
        guard info.size <= 32, let output = call(.readKey, key: key, size: info.size) else { return nil }
        return Array(output[Self.bytesOffset ..< Self.bytesOffset + Int(info.size)])
    }

    private static func store(_ value: UInt32, into buffer: inout [UInt8], at offset: Int) {
        withUnsafeBytes(of: value.littleEndian) { bytes in
            for (index, byte) in bytes.enumerated() {
                buffer[offset + index] = byte
            }
        }
    }

    private static func load(_ buffer: [UInt8], at offset: Int) -> UInt32 {
        UInt32(buffer[offset]) | UInt32(buffer[offset + 1]) << 8
            | UInt32(buffer[offset + 2]) << 16 | UInt32(buffer[offset + 3]) << 24
    }
}

enum SMCError: Error, CustomStringConvertible {
    case noService
    case openFailed(kern_return_t)

    var description: String {
        switch self {
        case .noService: "no AppleSMC service"
        case let .openFailed(status): "IOServiceOpen refused: \(kernName(status))"
        }
    }
}

enum SMCKey {
    static func code(_ name: String) -> UInt32 {
        name.utf8.prefix(4).reduce(0) { $0 << 8 | UInt32($1) }
    }

    static func name(_ code: UInt32) -> String {
        let bytes = [UInt8(code >> 24 & 0xFF), UInt8(code >> 16 & 0xFF), UInt8(code >> 8 & 0xFF), UInt8(code & 0xFF)]
        return sanitized(String(decoding: bytes.map { $0 >= 0x20 && $0 < 0x7F ? $0 : 0x3F }, as: UTF8.self))
    }

    /// Decodes the value types seen on this Mac. Returns nil for types the probe does not read.
    static func decode(_ bytes: [UInt8], type: UInt32) -> Double? {
        func bigEndian(_ count: Int) -> UInt64? {
            guard bytes.count >= count else { return nil }
            return bytes.prefix(count).reduce(0) { $0 << 8 | UInt64($1) }
        }
        switch name(type) {
        case "flt ":
            guard bytes.count >= 4 else { return nil }
            let bits = UInt32(bytes[0]) | UInt32(bytes[1]) << 8 | UInt32(bytes[2]) << 16 | UInt32(bytes[3]) << 24
            return Double(Float(bitPattern: bits))
        case "ui8 ", "flag": return bigEndian(1).map { Double($0) }
        case "ui16": return bigEndian(2).map { Double($0) }
        case "ui32": return bigEndian(4).map { Double($0) }
        case "si8 ": return bigEndian(1).map { Double(Int8(truncatingIfNeeded: $0)) }
        case "si16": return bigEndian(2).map { Double(Int16(truncatingIfNeeded: $0)) }
        case "sp78": return bigEndian(2).map { Double(Int16(truncatingIfNeeded: $0)) / 256 }
        case "fpe2": return bigEndian(2).map { Double($0) / 4 }
        default: return nil
        }
    }
}

/// SMC keys that look like sensors, read on each sample. With `fansOnly`, only each fan's actual
/// speed (`FnAc` for n below `FNum`), looked up by name without enumerating the key table: the
/// small set a product would poll.
final class SMCSource: SensorSource {
    let fansOnly: Bool
    let documentation = Documentation.undocumented

    private struct Key {
        let code: UInt32
        let name: String
        let info: SMCReader.KeyInfo
        let category: Category
    }

    private var reader: SMCReader?
    private var keys: [Key] = []
    private(set) var totalKeys = 0
    private(set) var typeCounts: [String: Int] = [:]
    private(set) var enumerationSeconds = 0.0

    init(fansOnly: Bool = false) {
        self.fansOnly = fansOnly
    }

    var id: String { fansOnly ? "smc-fans" : "smc" }

    var interface: String {
        fansOnly
            ? "AppleSMC user client: FNum, then FnAc for each fan"
            : "AppleSMC user client (IOConnectCallStructMethod, selector 2): key info, key at index, read"
    }

    func open() -> String? {
        switch SMCReader.open() {
        case let .failure(error):
            return error.description
        case let .success(reader):
            self.reader = reader
        }
        if fansOnly { return openFans() }
        guard let reader, let count = reader.keyCount() else { return "could not read the key count (#KEY)" }
        totalKeys = count
        let start = monotonicSeconds()
        for index in 0 ..< count {
            guard let code = reader.key(at: index), let info = reader.keyInfo(code) else { continue }
            let name = SMCKey.name(code)
            typeCounts[SMCKey.name(info.type), default: 0] += 1
            guard let category = Self.category(of: name),
                  let bytes = reader.read(code, info: info),
                  let value = SMCKey.decode(bytes, type: info.type),
                  category == .fan ? Self.isFanKey(name) : Self.plausible(value, category) else { continue }
            keys.append(Key(code: code, name: name, info: info, category: category))
        }
        enumerationSeconds = monotonicSeconds() - start
        return keys.isEmpty ? "no sensor-like keys" : nil
    }

    private func openFans() -> String? {
        guard let reader, let count = fanCount() else { return "no FNum key" }
        guard count > 0 else { return "FNum is 0: no fans" }
        for fan in 0 ..< min(count, 10) {
            let name = "F\(fan)Ac"
            let code = SMCKey.code(name)
            guard let info = reader.keyInfo(code) else { continue }
            keys.append(Key(code: code, name: name, info: info, category: .fan))
        }
        return keys.isEmpty ? "no FnAc keys" : nil
    }

    func sample() -> [Reading] {
        guard let reader else { return [] }
        var readings: [Reading] = []
        readings.reserveCapacity(keys.count)
        for key in keys {
            guard let bytes = reader.read(key.code, info: key.info),
                  let value = SMCKey.decode(bytes, type: key.info.type) else { continue }
            readings.append(Reading(category: key.category, name: key.name, value: value, unit: Self.unit(key)))
        }
        return readings
    }

    /// Number of fans reported by `FNum`, or nil when the key is missing.
    func fanCount() -> Int? {
        guard let reader, let info = reader.keyInfo(SMCKey.code("FNum")),
              let bytes = reader.read(SMCKey.code("FNum"), info: info) else { return nil }
        return SMCKey.decode(bytes, type: info.type).map { Int($0) }
    }

    private static func category(of name: String) -> Category? {
        switch name.first {
        case "T": .temperature
        case "F": .fan
        case "P": .power
        case "V": .voltage
        case "I": .current
        default: nil
        }
    }

    /// Fan keys are kept even at zero, since a stopped fan reads 0: the fan count (`FNum`) and,
    /// per fan n, actual (`FnAc`), minimum (`FnMn`), maximum (`FnMx`) and target (`FnTg`) speed.
    private static func isFanKey(_ name: String) -> Bool {
        if name == "FNum" { return true }
        let characters = Array(name)
        guard characters.count == 4, characters[1].isNumber else { return false }
        return ["Ac", "Mn", "Mx", "Tg"].contains(String(characters[2 ... 3]))
    }

    /// Drops keys that hold no live value: zero, not finite, or out of any physical range.
    private static func plausible(_ value: Double, _ category: Category) -> Bool {
        guard value.isFinite, value != 0 else { return false }
        switch category {
        case .temperature: return value > 1 && value < 150
        case .power: return value > 0 && value < 1000
        case .voltage: return value > 0 && value < 100
        case .current: return value > 0 && value < 100
        default: return false
        }
    }

    private static func unit(_ key: Key) -> String {
        switch key.category {
        case .temperature: "C"
        case .fan: key.name.hasSuffix("Md") || key.name == "FNum" ? "" : "rpm"
        case .power: "W"
        case .voltage: "V"
        case .current: "A"
        default: ""
        }
    }
}
