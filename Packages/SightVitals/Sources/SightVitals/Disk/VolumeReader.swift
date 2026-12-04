// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
import SightCore

/// Reads the mounted volumes a person would recognize, and the space on each. Makes the system calls and nothing
/// else; `DiskSpaceReadings` turns what it returns into readings.
///
/// Reading a volume can block, and reading the Finder figure costs several milliseconds of CPU per volume, so this
/// runs on the space source's own queue, never on the shared cooperative pool.
enum VolumeReader {
    private static let log = SightLog(.vitals)

    private static let factKeys: Set<URLResourceKey> = [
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

    /// The volumes Finder would show, with their space when `includingSpace` is true and the volume is known to be
    /// local. Hidden volumes (the system's own helper volumes) are skipped, so the startup disk appears once.
    static func read(includingSpace: Bool) throws(SampleFailure) -> VolumeSnapshot {
        // No keys to prefetch: asking for a resource value of a network volume could wait on its server.
        guard let urls = FileManager.default.mountedVolumeURLs(
            includingResourceValuesForKeys: [],
            options: [.skipHiddenVolumes]
        ) else {
            throw .readFailed
        }
        let local = localMounts()
        return VolumeSnapshot(volumes: urls.map { volume(at: $0, local: local, includingSpace: includingSpace) })
    }

    private static func volume(
        at url: URL,
        local: [ObservedString: Bool],
        includingSpace: Bool
    ) -> VolumeSnapshot.Volume {
        // Both this path and the kernel's list must be valid UTF-8 to match; a volume that cannot be matched is not
        // known to be local, and is not read.
        let path = url.withUnsafeFileSystemRepresentation { $0.flatMap(String.init(validatingCString:)) }
            .map(ObservedString.init)
        let isLocal = path.flatMap { local[$0] }
        let mountPath = path ?? ObservedString(url.path(percentEncoded: false))

        // Not known to be local: ask the volume nothing. Its name comes from where it is mounted, with no I/O.
        guard isLocal == true else {
            return VolumeSnapshot.Volume(
                mountPath: mountPath,
                uuid: nil,
                name: .known(ObservedString(url.lastPathComponent)),
                isStartup: .unknown(.notReported),
                isInternal: .unknown(.notReported),
                isRemovable: .unknown(.notReported),
                isNetwork: isLocal == false ? .known(true) : .unknown(.notReported),
                space: nil
            )
        }

        let values: URLResourceValues?
        do {
            values = try url.resourceValues(forKeys: includingSpace ? factKeys.union(spaceKeys) : factKeys)
        } catch {
            let code = (error as NSError).code
            log.info("Disk space: a volume's values could not be read, error \(code, privacy: .public)")
            values = nil
        }
        return VolumeSnapshot.Volume(
            mountPath: mountPath,
            uuid: values?.volumeUUIDString.flatMap(UUID.init(uuidString:)).map { ObservedString($0.uuidString) },
            name: observed(values?.volumeLocalizedName.flatMap { $0.isEmpty ? nil : ObservedString($0) }),
            isStartup: observed(values?.volumeIsRootFileSystem),
            isInternal: observed(values?.volumeIsInternal),
            isRemovable: observed(values?.volumeIsRemovable),
            isNetwork: .known(false),
            space: includingSpace ? VolumeSnapshot.Space(
                total: values?.volumeTotalCapacity.map(Int64.init),
                free: values?.volumeAvailableCapacity.map(Int64.init),
                available: values?.volumeAvailableCapacityForImportantUsage
            ) : nil
        )
    }

    private static func observed<Value>(_ value: Value?) -> Observed<Value> {
        value.map { .known($0) } ?? .unknown(.notReported)
    }

    /// Whether each mounted file system is local, by mount path, from the kernel's list of mounts as it already
    /// stands. `MNT_NOWAIT` asks no file system for anything (getfsstat(2)), so a network server that does not answer
    /// cannot hold this up. Empty if the list cannot be read.
    private static func localMounts() -> [ObservedString: Bool] {
        let count = getfsstat(nil, 0, MNT_NOWAIT)
        guard count > 0 else { return [:] }
        // Room for a few more, in case something was mounted between the two calls.
        var mounts = Array(repeating: Darwin.statfs(), count: Int(count) + 8)
        let filled = mounts.withUnsafeMutableBufferPointer { buffer in
            getfsstat(buffer.baseAddress, Int32(buffer.count * MemoryLayout<Darwin.statfs>.stride), MNT_NOWAIT)
        }
        guard filled > 0 else { return [:] }
        var local: [ObservedString: Bool] = [:]
        for mount in mounts.prefix(Int(filled)) {
            // f_mntonname is a fixed array of C characters ending in a zero byte.
            let path = withUnsafeBytes(of: mount.f_mntonname) { bytes in
                String(bytes: bytes.prefix { $0 != 0 }, encoding: .utf8)
            }
            if let path {
                local[ObservedString(path)] = mount.f_flags & UInt32(MNT_LOCAL) != 0
            }
        }
        return local
    }
}
