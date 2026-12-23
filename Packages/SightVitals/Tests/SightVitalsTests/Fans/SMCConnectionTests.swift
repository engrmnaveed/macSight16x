// SPDX-License-Identifier: Apache-2.0

import Darwin
@testable import SightVitals
import Testing

/// The made-up controller stands in for `SMCConnection`, so it cannot see what that file sends by itself, or a source
/// that goes around it. The tests here read the code for both, and `PinnedCodeTests` compares it whole, with the file
/// that makes the blocks. What that file refuses to send is tested on no connection at all.
///
/// No ordinary test opens the controller. The measurement test does, when asked for.
struct SMCConnectionTests {
    static let file = DeviceRegistryTests.sources.appending(path: "Fans/SMCConnection.swift")

    @Test func `a class no driver has cannot be opened`() {
        #expect(throws: SMCFailure.noDriver) { try SMCConnection.open("SightNoSuchClass") }
    }

    @Test func `the file that makes the calls names no driver and no key, and makes each call once`() throws {
        let code = try DeviceRegistryTests.code(of: Self.file)
        #expect(!code.contains("\""))
        // The numbers in it are zero, the driver's one method, the two commands that read, and the command's place.
        #expect(Set(DeviceRegistryTests.names(/\b(\d\w*)/, in: code)) == ["0", "2", "5", "9", "42"])
        #expect(Set(DeviceRegistryTests.names(/\b(k[A-Z]\w+|KERN_\w+)/, in: code))
            == ["kIOMainPortDefault", "KERN_SUCCESS"])
        #expect(DeviceRegistryTests.names(/\b(IO[A-Z]\w*(?:\([^)]*\))?)/, in: code) == [
            "IOKit",
            "IOServiceMatching(className)",
            "IOServiceGetMatchingService(kIOMainPortDefault, matching)",
            "IOObjectRelease(service)",
            "IOServiceOpen(service, mach_task_self_, 0, &connection)",
            "IOServiceClose(connection)",
            "IOConnectCallStructMethod(connection, 2, bytes, bytes.count, &answer, &size)",
        ])
    }

    /// A source that asks `SMCConnection` itself goes around the opener a test gives it, and the test does not see what
    /// it sends. So this Mac's controller is handed to the fan source, as it is, and to nothing else.
    @Test func `one source is handed the controller as it is, and no code opens or calls it itself`() throws {
        let uses = try DeviceRegistryTests.lines { line in
            let code = line.replacing("SMCConnection.Opener", with: "").replacing("SMCConnection.Sender", with: "")
            return !DeviceRegistryTests.names(/\b(SMCConnection|IOConnect\w*|io_connect_t)\b/, in: code).isEmpty
        }
        #expect(uses.filter { $0.key != "SMCConnection.swift" } == [
            "FanSource.swift": [
                "self.init(open: { name throws(SMCFailure) in try SMCConnection.open(name) }, "
                    + "pause: .milliseconds(250))",
            ],
        ])
        // The driver's class is named in one place and opened from one, and each question is sent from one.
        let named = try DeviceRegistryTests.lines { line in
            line.contains("AppleSMC") || !DeviceRegistryTests.names(/\b((?:open|send)\([^)])/, in: line).isEmpty
        }
        #expect(named.filter { $0.key != "SMCConnection.swift" } == [
            "FanSource.swift": uses["FanSource.swift"],
            "FanReader.swift": [
                #"private static let driverClass = "AppleSMC""#,
                "send = try open(Self.driverClass)",
                "guard let answer = try SMCReply(send(.layout(of: key))), answer.says(key.layout) else { return nil }",
                "return try SMCReply(send(.value(of: key)))?.value(key.layout)",
            ],
        ])
    }

    // MARK: - Blocks

    /// The names of every key there is, written out as decision #42 C has them.
    static let names = ["FNum"] + ["0", "1", "2", "3", "4", "5", "6", "7", "8", "9"].flatMap { fan in
        ["F\(fan)Ac", "F\(fan)Mn", "F\(fan)Mx"]
    }

    static let keys = [FanKey.count] + FanKey.fans.flatMap { [$0.speed, $0.minimum, $0.maximum] }

    @Test func `there are thirty-one keys, and each is one the decision allows`() {
        let codes = Self.names.map { name in name.utf8.reduce(UInt32(0)) { $0 * 256 + UInt32($1) } }
        #expect(Self.keys.map(\.code) == codes)
        #expect(Self.keys.count == 31)
    }

    /// Everything that can be sent, whole: a block is 80 bytes, with the key, the size of its value and the command in
    /// their places, and zeros everywhere else.
    @Test func `every block there can be asks for a layout or a value, and none writes`() {
        for (name, key) in zip(Self.names, Self.keys) {
            var expected = [UInt8](repeating: 0, count: 80)
            expected.replaceSubrange(0 ..< 4, with: name.utf8.reversed())
            expected[42] = 9
            #expect(SMCBlock.layout(of: key).bytes == expected)
            expected[28] = name == "FNum" ? 1 : 4
            expected[42] = 5
            #expect(SMCBlock.value(of: key).bytes == expected)
        }
    }

    /// What macOS says to a call on no connection at all. The tests below send on none, so nothing they send, refused
    /// here or not, can reach a driver.
    static let noConnection = SMCFailure.refused(MACH_SEND_INVALID_DEST)

    /// A block with these bytes, made past the compiler, as no code of the package may.
    static func forged(_ bytes: [UInt8]) -> SMCBlock {
        unsafeBitCast(bytes, to: SMCBlock.self)
    }

    static func failure(sending block: SMCBlock) -> SMCFailure? {
        do throws(SMCFailure) {
            _ = try SMCConnection.sender(on: 0)(block)
            return nil
        } catch {
            return error
        }
    }

    @Test func `each question goes out`() {
        for key in Self.keys {
            #expect(Self.failure(sending: .layout(of: key)) == Self.noConnection)
            #expect(Self.failure(sending: .value(of: key)) == Self.noConnection)
            #expect(Self.failure(sending: Self.forged(SMCBlock.value(of: key).bytes)) == Self.noConnection)
        }
    }

    /// Every command there can be, so the one that writes is among them, whatever its number.
    @Test func `a block with any command but the two that read is refused before the call, however it was made`() {
        for key in Self.keys {
            for question in [SMCBlock.layout(of: key), .value(of: key)] {
                for command in UInt8.min ... .max where command != 5 && command != 9 {
                    var bytes = question.bytes
                    bytes[42] = command
                    #expect(Self.failure(sending: Self.forged(bytes)) == .notAQuestion)
                }
            }
        }
    }

    @Test(arguments: ["F0Tg", "F0Md", "FNuM", "FAAc", "TC0P", "PSTR", "\0\0\0\0"])
    func `a question for any key but the allowed ones is refused before the call`(name: String) {
        for question in [SMCBlock.layout(of: FanKey.fans[0].speed), .value(of: FanKey.fans[0].speed)] {
            var bytes = question.bytes
            bytes.replaceSubrange(0 ..< 4, with: name.utf8.reversed())
            #expect(Self.failure(sending: Self.forged(bytes)) == .notAQuestion)
        }
    }

    @Test func `a question with anything added to it, or of another length, is refused before the call`() {
        for question in [SMCBlock.layout(of: FanKey.count), .value(of: FanKey.fans[1].maximum)] {
            for place in question.bytes.indices {
                var bytes = question.bytes
                bytes[place] ^= 0x80
                #expect(Self.failure(sending: Self.forged(bytes)) == .notAQuestion)
            }
            for bytes in [[], Array(question.bytes.dropLast()), question.bytes + [0]] {
                #expect(Self.failure(sending: Self.forged(bytes)) == .notAQuestion)
            }
        }
    }

    // MARK: - The code that makes them

    /// The compiler sees to it that no other file makes a block or a key, but by a cast. This sees to the files that
    /// can.
    @Test func `no code makes a block but the two questions, or a key but the allowed ones`() throws {
        let blocks = try DeviceRegistryTests.lines { !DeviceRegistryTests.names(/\b(SMCBlock\()/, in: $0).isEmpty }
        #expect(blocks == [
            "SMCBlock.swift": [
                "SMCBlock(.layout, key, size: 0)",
                "SMCBlock(.value, key, size: UInt32(key.layout.size))",
            ],
        ])
        let keys = try DeviceRegistryTests.lines { !DeviceRegistryTests.names(/\b(FanKey\()/, in: $0).isEmpty }
        #expect(keys == [
            "FanKey.swift": [
                #"static let count = FanKey("FNum", .byte)"#,
                #"speed: FanKey("F\(index)Ac", .float),"#,
                #"minimum: FanKey("F\(index)Mn", .float),"#,
                #"maximum: FanKey("F\(index)Mx", .float)"#,
            ],
        ])
    }
}
