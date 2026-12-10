// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightCapture
import Testing

/// What the reader holds, by construction: its own buffers within `PcapngLimits.readerBufferBytes`, and each block it
/// returns keeping no more of the file than the block's own length. Counted exactly on the worst files, with no
/// measurement of the process.
struct PcapngMemoryBoundTests {
    /// The worst files for memory: packets of the largest size, blocks full of text that is not UTF-8, and sections
    /// with as many interfaces as they may have, each with a long name, then a packet of the largest size.
    static let worstFiles: [(String, [UInt8])] = {
        let largestPacket = Raw.packet(data: [UInt8](repeating: 1, count: PcapngLimits.blockBytes - 32))
        let largest = Raw.headerAndInterface + (0 ..< 3).flatMap { _ in largestPacket }
        let comment = Raw.option(1, [UInt8](repeating: 0xFF, count: 2040))
        let text = Raw.headerAndInterface
            + (0 ..< 3)
            .flatMap { _ in Raw.packet(options: (0 ..< PcapngLimits.optionsPerBlock).flatMap { _ in comment }) }
        let name = Raw.option(2, [UInt8](repeating: 0x61, count: 200))
        let section = Raw.header + (0 ..< PcapngLimits.interfacesPerSection)
            .flatMap { _ in Raw.interface(options: name) }
        let interfaces = section + largestPacket + section + largestPacket
        return [("largest packets", largest), ("hostile text", text), ("most interfaces", interfaces)]
    }()

    /// The bytes of the file a block keeps: its data, every option's value and every kept body.
    static func keptBytes(_ block: PcapngBlock) -> Int {
        func common(_ comments: [PcapngText], _ custom: [PcapngCustomOption], _ others: [PcapngOption]) -> Int {
            let customBytes = custom.reduce(0) { total, option in
                switch option.value {
                case let .text(text): total + 4 + text.bytes.count
                case let .binary(bytes): total + 4 + bytes.count
                }
            }
            return comments.reduce(0) { $0 + $1.bytes.count } + customBytes + others.reduce(0) { $0 + $1.value.count }
        }
        func text(_ values: PcapngText?...) -> Int {
            values.reduce(0) { $0 + ($1?.bytes.count ?? 0) }
        }
        switch block {
        case let .section(section):
            return text(section.hardware, section.operatingSystem, section.application)
                + common(section.comments, section.custom, section.others)
        case let .interface(interface):
            return text(interface.name, interface.interfaceDescription, interface.operatingSystem, interface.hardware)
                + text(interface.timeZoneName) + common(interface.comments, interface.custom, interface.others)
                + (interface.macAddress?.count ?? 0) + (interface.euiAddress?.count ?? 0)
                + 8 * interface.ipv4Addresses.count + 17 * interface.ipv6Addresses.count
        case let .packet(packet):
            return packet.data.count + common(packet.comments, packet.custom, packet.others)
                + packet.hashes.reduce(0) { $0 + 1 + $1.value.count } + packet.verdicts
                .reduce(0) { $0 + 1 + $1.value.count }
        case let .other(other):
            if case let .kept(body) = other.content {
                return body.count
            }
            return 0
        }
    }

    @Test(arguments: worstFiles)
    func `the reader's own buffers and each block it returns stay within their bounds`(
        _ name: String,
        file: [UInt8]
    ) throws {
        try FileSourceTests.withTemporaryFolder { folder in
            let url = folder.appending(path: "worst.pcapng")
            try Data(file).write(to: url)
            var reader = try PcapngReader(fileHandle: FileHandle(forReadingFrom: url))
            var mostHeld = 0
            var blocks = 0
            var keptMore: [Int] = []
            var start = reader.offset
            while let block = try reader.next() {
                let length = reader.offset - start
                start = reader.offset
                blocks += 1
                mostHeld = max(mostHeld, reader.heldBytes)
                if Self.keptBytes(block) > length {
                    keptMore.append(blocks)
                }
            }
            print("\(name): \(blocks) blocks; the reader's own buffers held at most \(mostHeld) bytes")
            #expect(mostHeld <= PcapngLimits.readerBufferBytes, "\(name)")
            #expect(keptMore.isEmpty, "\(name): blocks that kept more than their length: \(keptMore.prefix(5))")
            #expect(blocks > 3)
        }
    }
}
