// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
import SightCore

/// Reads the mounted volumes a person would recognize, and the space on each. Makes the system calls and nothing
/// else; `DiskSpaceReadings` turns what it returns into readings.
///
/// The list comes from the kernel's table of mounts alone, which asks no file system anything, and a volume that is
/// not local is never touched: no call reaches a network share, so a server that stops answering cannot hold up the
/// read (docs/engineering/vitals/disk.md §3). Reading a local volume can still block, and the Finder figure costs
/// several milliseconds of CPU per volume, so this runs on the space source's own queue, off the cooperative pool.
enum VolumeReader {
    /// One mounted file system, as the kernel's table of mounts lists it.
    struct Mount: Sendable, Equatable {
        /// Where it is mounted. Untrusted.
        let path: ObservedString
        /// Whether the kernel marks it local (`MNT_LOCAL`).
        let isLocal: Bool
        /// Whether Finder may show it: the kernel does not mark it `MNT_DONTBROWSE`.
        let isBrowsable: Bool
    }

    /// Reads resource values of the volume at a URL.
    typealias ValueReader = (URL, Set<URLResourceKey>) throws -> URLResourceValues

    private static let log = SightLog(.vitals)

    private static let factKeys: Set<URLResourceKey> = [
        .isHiddenKey,
        .volumeLocalizedNameKey,
        .volumeUUIDStringKey,
        .volumeIsRootFileSystemKey,
        .volumeIsInternalKey,
        .volumeIsRemovableKey,
    ]

    private static let spaceKeys: Set<URLResourceKey> = [
        .volumeTotalCapacityKey,
        .volumeAvailableCapacityKey,
        .volumeAvailableCapacityForImportantUsageKey,
    ]

    /// The volumes Finder would show, with their space when `includingSpace` is true and the volume is local.
    static func read(includingSpace: Bool) throws(SampleFailure) -> VolumeSnapshot {
        try read(includingSpace: includingSpace, mounts: mounts()) { url, keys in
            try url.resourceValues(forKeys: keys)
        }
    }

    /// The volumes among `mounts` that Finder would show, asking `values` about local ones only.
    ///
    /// Mounts marked `MNT_DONTBROWSE` (the system's helper volumes, simulator runtimes) are left out, so the startup
    /// disk appears once. A local volume whose root is hidden is left out too, as Finder leaves it out. A volume that
    /// is not local is listed from the table alone: its name is the last part of its mount path.
    ///
    /// A local volume mounted at or under the path of a mount that is not local (a disk image at `/Volumes/Share/img`
    /// while `/Volumes/Share` is a network share) is left out as well: looking its path up goes through the share, so
    /// asking it anything could wait on the share's server. That is decided from the table alone.
    static func read(includingSpace: Bool, mounts: [Mount], values: ValueReader) -> VolumeSnapshot {
        let shares = mounts.filter { !$0.isLocal }.map(\.path.untrusted)
        let volumes = mounts.filter(\.isBrowsable).compactMap { mount -> VolumeSnapshot.Volume? in
            guard mount.isLocal else { return otherVolume(at: mount.path) }
            guard !shares.contains(where: { isAtOrUnder(mount.path.untrusted, $0) }) else { return nil }
            return localVolume(at: mount.path, includingSpace: includingSpace, values: values)
        }
        return VolumeSnapshot(volumes: volumes)
    }

    /// Whether `path` is `other`, or a path inside it. Whole components only: `/Volumes/Share 2` is not inside
    /// `/Volumes/Share`.
    static func isAtOrUnder(_ path: String, _ other: String) -> Bool {
        path == other || path.hasPrefix(other.hasSuffix("/") ? other : other + "/")
    }

    private static func otherVolume(at path: ObservedString) -> VolumeSnapshot.Volume {
        // Building a URL with `isDirectory` given touches nothing on disk.
        let name = URL(fileURLWithPath: path.untrusted, isDirectory: true).lastPathComponent
        return VolumeSnapshot.Volume(
            mountPath: path,
            uuid: nil,
            name: name.isEmpty ? .unknown(.notReported) : .known(ObservedString(name)),
            isStartup: .unknown(.notReported),
            isInternal: .unknown(.notReported),
            isRemovable: .unknown(.notReported),
            isLocal: false,
            space: nil
        )
    }

    private static func localVolume(
        at path: ObservedString,
        includingSpace: Bool,
        values: ValueReader
    ) -> VolumeSnapshot.Volume? {
        let url = URL(fileURLWithPath: path.untrusted, isDirectory: true)
        let read: URLResourceValues?
        do {
            read = try values(url, includingSpace ? factKeys.union(spaceKeys) : factKeys)
        } catch {
            let code = (error as NSError).code
            log.info("Disk space: a volume's values could not be read, error \(code, privacy: .public)")
            read = nil
        }
        if read?.isHidden == true {
            return nil
        }
        return VolumeSnapshot.Volume(
            mountPath: path,
            uuid: read?.volumeUUIDString.flatMap(UUID.init(uuidString:)).map { ObservedString($0.uuidString) },
            name: observed(read?.volumeLocalizedName.flatMap { $0.isEmpty ? nil : ObservedString($0) }),
            isStartup: observed(read?.volumeIsRootFileSystem),
            isInternal: observed(read?.volumeIsInternal),
            isRemovable: observed(read?.volumeIsRemovable),
            isLocal: true,
            space: includingSpace ? VolumeSnapshot.Space(
                total: read?.volumeTotalCapacity.map(Int64.init),
                free: read?.volumeAvailableCapacity.map(Int64.init),
                available: read?.volumeAvailableCapacityForImportantUsage
            ) : nil
        )
    }

    private static func observed<Value>(_ value: Value?) -> Observed<Value> {
        value.map { .known($0) } ?? .unknown(.notReported)
    }

    /// The kernel's table of mounts as it already stands. `MNT_NOWAIT` asks no file system for anything
    /// (getfsstat(2)), so a network server that does not answer cannot hold this up. A mount whose path is not valid
    /// UTF-8 is left out.
    static func mounts() throws(SampleFailure) -> [Mount] {
        let count = getfsstat(nil, 0, MNT_NOWAIT)
        guard count > 0 else { throw .readFailed }
        // Room for a few more, in case something was mounted between the two calls.
        var table = Array(repeating: Darwin.statfs(), count: Int(count) + 8)
        let filled = table.withUnsafeMutableBufferPointer { buffer in
            getfsstat(buffer.baseAddress, Int32(buffer.count * MemoryLayout<Darwin.statfs>.stride), MNT_NOWAIT)
        }
        guard filled > 0 else { throw .readFailed }
        return table.prefix(Int(filled)).compactMap { entry in
            // f_mntonname is a fixed array of C characters ending in a zero byte.
            let path = withUnsafeBytes(of: entry.f_mntonname) { bytes in
                String(bytes: bytes.prefix { $0 != 0 }, encoding: .utf8)
            }
            return path.map {
                Mount(
                    path: ObservedString($0),
                    isLocal: entry.f_flags & UInt32(MNT_LOCAL) != 0,
                    isBrowsable: entry.f_flags & UInt32(MNT_DONTBROWSE) == 0
                )
            }
        }
    }
}
