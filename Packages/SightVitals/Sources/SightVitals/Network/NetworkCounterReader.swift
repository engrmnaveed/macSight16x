// SPDX-License-Identifier: Apache-2.0

import Darwin
import SightCore

/// Reads every interface's 64-bit byte counters from the interface MIB, `ifmib(4)`.
///
/// The MIB is a table under the `net.link.generic` sysctl branch (net/if_mib.h): `IFMIB_SYSTEM`, `IFMIB_IFCOUNT`
/// gives the last row, and each row's `IFDATA_GENERAL` column is an `ifmibdata` holding the interface's name, flags
/// and `if_data64`. The table can have holes: a row that does not exist answers `ENOENT` and is skipped, as the
/// manual says. Each row carries its own name, so nothing can change between listing an interface and reading it.
///
/// The routing table's interface list (`NET_RT_IFLIST2`) is not used: for a process without a private entitlement it
/// gives each byte counter wrapped at 2^32 and rounded down to a multiple of 1,024
/// (docs/engineering/vitals/network.md).
enum NetworkCounterReader {
    /// Every interface the table has, in row order, or `nil` when the table is not there.
    static func read() -> [NetworkInterfaceCounters]? {
        guard let rows = lastRow() else { return nil }
        guard rows > 0 else { return [] }
        return (1 ... rows).compactMap { row in answer(row: row).flatMap(decode) }
    }

    /// The interface in one row's answer, or `nil` unless the answer holds at least a whole `ifmibdata` whose name
    /// is terminated, not empty, and UTF-8. A longer answer is read up to the end of the structure this code knows,
    /// so a later macOS that adds fields at the end does not make the source unavailable.
    static func decode(_ answer: [UInt8]) -> NetworkInterfaceCounters? {
        guard answer.count >= MemoryLayout<ifmibdata>.size else { return nil }
        let data = answer.withUnsafeBytes { $0.loadUnaligned(as: ifmibdata.self) }
        let name = withUnsafeBytes(of: data.ifmd_name) { Array($0) }
        guard let end = name.firstIndex(of: 0), end > 0, let text = String(validating: name[..<end], as: UTF8.self)
        else { return nil }
        return NetworkInterfaceCounters(
            name: ObservedString(text),
            linkType: data.ifmd_data.ifi_type,
            isUp: data.ifmd_flags & UInt32(IFF_UP) != 0,
            received: data.ifmd_data.ifi_ibytes,
            sent: data.ifmd_data.ifi_obytes
        )
    }

    /// The number of the table's last row, or `nil` when the table is not there. Interface indexes are 16 bits, so a
    /// larger answer is cut to that.
    private static func lastRow() -> Int? {
        var name: [Int32] = [CTL_NET, PF_LINK, NETLINK_GENERIC, IFMIB_SYSTEM, IFMIB_IFCOUNT]
        var count: UInt32 = 0
        var length = MemoryLayout<UInt32>.size
        guard sysctl(&name, UInt32(name.count), &count, &length, nil, 0) == 0, length == MemoryLayout<UInt32>.size
        else { return nil }
        return min(Int(count), Int(UInt16.max))
    }

    /// The bytes one row's general column answered, or `nil` when the row does not exist or could not be read. The
    /// buffer has room for the structure to grow to twice its size; the system writes no more than the buffer
    /// holds and says how much it wrote, which `decode` checks.
    private static func answer(row: Int) -> [UInt8]? {
        var name: [Int32] = [CTL_NET, PF_LINK, NETLINK_GENERIC, IFMIB_IFDATA, Int32(row), IFDATA_GENERAL]
        var buffer = [UInt8](repeating: 0, count: 2 * MemoryLayout<ifmibdata>.size)
        var length = buffer.count
        let result = buffer
            .withUnsafeMutableBytes { sysctl(&name, UInt32(name.count), $0.baseAddress, &length, nil, 0) }
        guard result == 0 else { return nil }
        return Array(buffer.prefix(length))
    }
}
