// SPDX-License-Identifier: Apache-2.0

import Darwin
import SightCore
@testable import SightVitals
import Testing

struct NetworkCounterReaderTests {
    /// A made-up answer from one row of the interface MIB: an `ifmibdata`, as bytes.
    static func answer(
        name: [UInt8] = Array("en9".utf8),
        flags: Int32 = IFF_UP | IFF_RUNNING,
        received: UInt64 = 1_234_567_890_123,
        sent: UInt64 = 98765
    ) -> [UInt8] {
        var data = ifmibdata()
        withUnsafeMutableBytes(of: &data.ifmd_name) { buffer in
            buffer.copyBytes(from: name.prefix(buffer.count))
        }
        data.ifmd_flags = UInt32(flags)
        data.ifmd_data.ifi_type = UInt8(IFT_ETHER)
        data.ifmd_data.ifi_ibytes = received
        data.ifmd_data.ifi_obytes = sent
        return withUnsafeBytes(of: data) { Array($0) }
    }

    @Test func `a row gives the interface's name, type, state and counters`() {
        #expect(NetworkCounterReader.decode(Self.answer()) == NetworkInterfaceCounters(
            name: ObservedString("en9"),
            linkType: UInt8(IFT_ETHER),
            isUp: true,
            received: 1_234_567_890_123,
            sent: 98765
        ))
    }

    @Test func `counters keep all 64 bits`() {
        let decoded = NetworkCounterReader.decode(Self.answer(received: .max, sent: 1 << 40))
        #expect(decoded?.received == .max)
        #expect(decoded?.sent == 1 << 40)
    }

    @Test func `an interface that is down says so`() {
        #expect(NetworkCounterReader.decode(Self.answer(flags: IFF_BROADCAST))?.isUp == false)
    }

    @Test func `the longest name that fits is kept`() {
        let name = Array("abcdefghijklmno".utf8)
        #expect(NetworkCounterReader.decode(Self.answer(name: name))?.name == ObservedString("abcdefghijklmno"))
    }

    @Test(arguments: [
        // An empty name, a name that fills the field with no end, and a name that is not UTF-8.
        NetworkCounterReaderTests.answer(name: []),
        NetworkCounterReaderTests.answer(name: [UInt8](repeating: 0x61, count: Int(IFNAMSIZ))),
        NetworkCounterReaderTests.answer(name: [0x65, 0xFF, 0x30]),
    ])
    func `a row without a usable name gives no interface`(answer: [UInt8]) {
        #expect(NetworkCounterReader.decode(answer) == nil)
    }

    @Test func `an answer that is not one whole row gives no interface`() {
        let whole = Self.answer()
        #expect(NetworkCounterReader.decode([]) == nil)
        #expect(NetworkCounterReader.decode(Array(whole.dropLast())) == nil)
        #expect(NetworkCounterReader.decode(Array(whole.prefix(MemoryLayout<ifmibdata>.size / 2))) == nil)
    }

    @Test func `a longer answer is read up to the structure this code knows`() {
        let longer = Self.answer() + [UInt8](repeating: 0xEE, count: 64)
        #expect(NetworkCounterReader.decode(longer) == NetworkCounterReader.decode(Self.answer()))
        #expect(NetworkCounterReader.decode(longer) != nil)
    }

    @Test func `this Mac's table has a loopback interface that is up, and no name twice`() throws {
        let interfaces = try #require(NetworkCounterReader.read())
        #expect(interfaces.contains { $0.linkType == UInt8(IFT_LOOP) && $0.isUp })
        #expect(Set(interfaces.map(\.name)).count == interfaces.count)
    }
}
