// SPDX-License-Identifier: Apache-2.0

import S3Shared
import SightCapture

/// The header the `pktap` device puts before each packet, with the program behind it.
///
/// The layout is the one tcpdump.org publishes for `LINKTYPE_PKTAP`
/// (https://www.tcpdump.org/linktypes/LINKTYPE_PKTAP.html), in its two versions; every number is little-endian. Apple's
/// SDK declares the link type and no layout. Whether today's macOS follows that page is still open (**Verify**): in
/// sitting 1 no packet that came through `tcpdump` had this header. Only what the tally counts is read. A name is
/// compared with one fixed name and not kept.
struct TapHeader {
    /// Which of the published layouts the header has.
    enum Version: String, ReportEnum {
        case one, two
    }

    /// A process as the header names it: its number (0 is "not known") and whether its name is the lab's.
    struct Program: Equatable {
        var process: UInt32
        var isLabName: Bool
    }

    /// `pcap/dlt.h` gives the tap this number on Apple's systems. In a file it is 258 (`PcapngLinkType.pktap`).
    static let systemLinkType = PcapngLinkType(rawValue: 149)

    static func isTap(_ link: PcapngLinkType) -> Bool {
        link == .pktap || link == systemLinkType
    }

    var version: Version
    /// Where the packet itself starts.
    var length: Int
    /// The kind of header the packet itself starts with.
    var innerLink: PcapngLinkType
    var interface: InterfaceKind
    var direction: Direction
    var program: Program
    var effective: Program

    private static let versionTwoFlag: UInt64 = 0x0008_0000
    /// Record type 1 says that a packet follows.
    private static let packetFollows: UInt64 = 1
    private static let interfaceNameBytes = 24
    private static let programNameBytes = 20

    /// Reads the header at the start of `bytes`; nil when it is cut short, its lengths disagree or no packet follows.
    init?(_ bytes: ByteWindow) {
        guard let flags = bytes.little(36, 4) else {
            return nil
        }
        if flags & Self.versionTwoFlag != 0 {
            self.init(versionTwo: bytes, flags: flags)
        } else {
            self.init(versionOne: bytes, flags: flags)
        }
    }

    private init?(versionOne bytes: ByteWindow, flags: UInt64) {
        guard let length = bytes.little(0, 4), length >= 108, length <= UInt64(bytes.count),
              bytes.little(4, 4) == Self.packetFollows,
              let link = bytes.little(8, 4), let innerLink = UInt16(exactly: link),
              let process = bytes.little(52, 4), let effective = bytes.little(84, 4)
        else {
            return nil
        }
        version = .one
        self.length = Int(length)
        self.innerLink = PcapngLinkType(rawValue: innerLink)
        interface = InterfaceKind(bytes, at: 12, limit: Self.interfaceNameBytes)
        direction = Direction(tapFlags: flags)
        program = Self.program(process, bytes, nameAt: 56)
        self.effective = Self.program(effective, bytes, nameAt: 88)
    }

    private init?(versionTwo bytes: ByteWindow, flags: UInt64) {
        guard let length = bytes.little(0, 1), length >= 40, length <= UInt64(bytes.count),
              let header = bytes.from(0, length: Int(length)),
              let link = header.little(6, 2), let process = header.little(28, 4), let effective = header.little(32, 4),
              let interfaceAt = header.little(3, 1), let programAt = header.little(4, 1),
              let effectiveAt = header.little(5, 1)
        else {
            return nil
        }
        version = .two
        self.length = Int(length)
        innerLink = PcapngLinkType(rawValue: UInt16(truncatingIfNeeded: link))
        // An offset of zero says that the field is not there.
        interface = interfaceAt < 40
            ? .notStated : InterfaceKind(header, at: Int(interfaceAt), limit: Self.interfaceNameBytes)
        direction = Direction(tapFlags: flags)
        program = Self.program(process, header, nameAt: programAt < 40 ? nil : Int(programAt))
        self.effective = Self.program(effective, header, nameAt: effectiveAt < 40 ? nil : Int(effectiveAt))
    }

    private static func program(_ process: UInt64, _ bytes: ByteWindow, nameAt offset: Int?) -> Program {
        Program(
            process: UInt32(truncatingIfNeeded: process),
            isLabName: offset.map { bytes.holds(Fixed.labName, at: $0, limit: programNameBytes) } ?? false
        )
    }
}

/// Which way a packet went.
enum Direction: String, ReportEnum {
    case sent, received, notStated

    init(tapFlags flags: UInt64) {
        switch flags & 0b11 {
        case 0b01: self = .received
        case 0b10: self = .sent
        default: self = .notStated
        }
    }

    init(_ flags: PcapngPacketFlags?) {
        switch flags?.direction {
        case .inbound: self = .received
        case .outbound: self = .sent
        default: self = .notStated
        }
    }
}

/// The kind of interface, from the letters its name starts with on macOS. The name itself is not kept.
enum InterfaceKind: String, ReportEnum {
    case loopback, ethernetOrWiFi, tunnel, wirelessDirect, bridge, other, notStated

    private static let prefixes: [(String, InterfaceKind)] = [
        ("lo", .loopback), ("en", .ethernetOrWiFi), ("utun", .tunnel), ("ipsec", .tunnel), ("awdl", .wirelessDirect),
        ("llw", .wirelessDirect), ("bridge", .bridge),
    ]

    /// The kind of the interface whose name is the field at `offset`: letters, then digits up to a zero or the limit.
    init(_ bytes: ByteWindow, at offset: Int, limit: Int) {
        guard let field = bytes.from(offset, length: limit), let first = field.byte(0), first != 0 else {
            self = .notStated
            return
        }
        self = Self.prefixes.first { prefix, _ in
            let length = prefix.utf8.count
            guard let next = field.byte(length), (UInt8(ascii: "0") ... UInt8(ascii: "9")).contains(next) else {
                return false
            }
            return field.holds(prefix, at: 0, limit: length)
        }?.1 ?? .other
    }
}
