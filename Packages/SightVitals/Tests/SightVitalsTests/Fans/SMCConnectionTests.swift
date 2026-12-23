// SPDX-License-Identifier: Apache-2.0

@testable import SightVitals
import Testing

/// The made-up controller stands in for `SMCConnection`, so it cannot see what that file sends by itself, or a source
/// that goes around it. The tests here read the code for both, and `PinnedCodeTests` compares it whole, with the file
/// that makes the blocks.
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
        // The numbers in it are zero and the driver's one method.
        #expect(Set(DeviceRegistryTests.names(/\b(\d\w*)/, in: code)) == ["0", "2"])
        #expect(Set(DeviceRegistryTests.names(/\b(k[A-Z]\w+|KERN_\w+)/, in: code))
            == ["kIOMainPortDefault", "KERN_SUCCESS"])
        #expect(DeviceRegistryTests.names(/\b(IO[A-Z]\w*(?:\([^)]*\))?)/, in: code) == [
            "IOKit",
            "IOServiceMatching(className)",
            "IOServiceGetMatchingService(kIOMainPortDefault, matching)",
            "IOObjectRelease(service)",
            "IOServiceOpen(service, mach_task_self_, 0, &connection)",
            "IOServiceClose(connection)",
            "IOConnectCallStructMethod(connection, 2, block.bytes, block.bytes.count, &answer, &size)",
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
        // The driver's class is named in one place, and so is each question.
        let named = try DeviceRegistryTests.lines { $0.contains("AppleSMC") || $0.contains("send(") }
        #expect(named.filter { $0.key != "SMCConnection.swift" } == [
            "FanReader.swift": [
                #"private static let driverClass = "AppleSMC""#,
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

    /// The compiler sees to it that no other file makes a block or a key. This sees to the files that can.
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
