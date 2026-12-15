// SPDX-License-Identifier: Apache-2.0

import Foundation

// The facts the filter takes from a new flow. Each is a number or one of a fixed set of cases: the flow's host name,
// addresses and its process's short name are read, sorted into these cases, and never kept. A process's path is read
// only off the hot path (QueuedReader.swift).

/// The direction a flow started in.
enum Direction: String, ReportEnum {
    case outbound, inbound, other
}

/// The address family of a socket flow.
enum Family: String, ReportEnum {
    case ipv4, ipv6, other
}

/// The transport of a socket flow.
enum Transport: String, ReportEnum {
    case tcp, udp, other
}

/// What kind of address the remote end of a flow has.
enum AddressClass: String, ReportEnum {
    case loopback
    /// RFC 1918, the shared address space of carrier-grade NAT (RFC 6598), and IPv6 unique local addresses.
    case privateNetwork
    case linkLocal
    case multicastOrBroadcast
    case unspecified
    case publicNetwork
    /// The endpoint is a name, not an address.
    case nameOnly
    /// The flow has no remote endpoint.
    case noEndpoint
    /// An endpoint of another kind.
    case otherEndpoint
}

/// The remote port, in the classes S1 asks about.
enum PortClass: String, ReportEnum {
    case none
    case dns
    case http
    case https
    case dnsOverTLS
    /// The fixed port of the spike's lab tool (`LabFixed.port`).
    case lab
    case other
}

/// What a flow's remote host name is, if it has one.
enum HostnameShape: String, ReportEnum {
    case absent, empty, ipLiteral, name
}

/// How long a flow's remote host name is, in bytes.
enum NameLength: String, ReportEnum {
    case zero, upTo15, upTo31, upTo63, upTo127, upTo253, over253
}

/// Which of the lab tool's three fixed names a flow's host name is, byte for byte.
enum LabName: String, ReportEnum {
    case none
    /// Looked up through the system resolver, then connected to by name (`LabFixed.systemResolverName`).
    case systemResolverName
    /// Connected to with a BSD socket to an address (`LabFixed.socketName`).
    case socketName
    /// Looked up through the program's own encrypted resolver (`LabFixed.ownResolverName`).
    case ownResolverName
}

/// The fixed values the filter and the lab tool (part 2 of the spike) share. Public, reserved names (RFC 2606) and a
/// port of our own choosing; none describes anyone's Mac.
enum LabFixed {
    static let systemResolverName = "example.com"
    static let socketName = "example.net"
    static let ownResolverName = "example.org"
    /// The port the lab tool's transfers use, so the filter can total their bytes apart from everything else.
    static let port: UInt16 = 47101
}

/// A process as a flow's audit token names it.
struct TokenFacts: Sendable, Equatable, Hashable {
    var pid: Int32
    var pidVersion: Int32
}

/// What a flow's audit token gave.
enum TokenRead: Sendable, Equatable {
    case absent
    /// Present, but not the size of an audit token.
    case malformed
    case present(TokenFacts)

    /// The process, when the token gave one.
    var facts: TokenFacts? {
        if case let .present(facts) = self {
            return facts
        }
        return nil
    }
}

/// When a process started, and its parent, from `proc_pidinfo`.
struct ProcessStart: Sendable, Equatable {
    var seconds: UInt64
    var microseconds: UInt64
    var parent: Int32

    /// Whether two reads give the same start. The parent is left out: a process whose parent ends is given another, and
    /// is still the same process.
    func sameStart(as other: ProcessStart) -> Bool {
        seconds == other.seconds && microseconds == other.microseconds
    }

    /// Whether this process started after the other.
    func started(after other: ProcessStart) -> Bool {
        (seconds, microseconds) > (other.seconds, other.microseconds)
    }
}

/// What reading a process's start gave.
enum ProcessRead: Sendable, Equatable {
    case read(ProcessStart)
    case failed(errno: Int32)
}

/// What a flow's remote host name is, without the name.
struct HostnameFacts: Sendable, Equatable {
    var shape: HostnameShape
    var length: NameLength
    var lab: LabName

    static let absent = HostnameFacts(shape: .absent, length: .zero, lab: .none)
}

/// A flow's identifier as two numbers, for the flow table.
struct FlowKey: Sendable, Equatable, Hashable {
    var high: UInt64
    var low: UInt64

    init(high: UInt64, low: UInt64) {
        self.high = high
        self.low = low
    }

    /// The key of a flow identifier. Copies sixteen bytes; allocates nothing.
    init(uuid: uuid_t) {
        var first: UInt64 = 0
        var second: UInt64 = 0
        withUnsafeBytes(of: uuid) { bytes in
            withUnsafeMutableBytes(of: &first) { $0.copyMemory(from: UnsafeRawBufferPointer(rebasing: bytes[0 ..< 8])) }
            withUnsafeMutableBytes(of: &second) {
                $0.copyMemory(from: UnsafeRawBufferPointer(rebasing: bytes[8 ..< 16]))
            }
        }
        high = first
        low = second
    }
}

/// Everything the filter takes from a new flow, as numbers and cases.
struct NewFlow: Sendable, Equatable {
    var key: FlowKey
    var isSocket: Bool
    var direction: Direction
    var family: Family
    var transport: Transport
    var appToken: TokenRead
    var processToken: TokenRead
    /// The start of the app token's process, read in the hot path; `nil` when there was no token to read it from.
    var start: ProcessRead?
    /// The class of the app token's process's short name, from the same read; `notRead` when it was not read.
    var appName = ShortName.notRead
    /// How long reading the start took, in nanoseconds (zero when it was not read).
    var startReadNs: UInt64
    var address: AddressClass
    var port: PortClass
    var hostname: HostnameFacts
    /// What the flow-time identifier made of the flow's processes (`FlowTimeIdentification`).
    var identity = FlowIdentity()
}
