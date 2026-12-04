// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightVitals
import Testing

struct VolumeReaderTests {
    static func mount(_ path: String, isLocal: Bool, isBrowsable: Bool) -> VolumeReader.Mount {
        VolumeReader.Mount(path: ObservedString(path), isLocal: isLocal, isBrowsable: isBrowsable)
    }

    /// A table of mounts like a Mac's, with a network share and a hidden local volume. Paths are made up.
    static let table = [
        mount("/", isLocal: true, isBrowsable: true),
        mount("/System/Volumes/Data", isLocal: true, isBrowsable: false),
        mount("/System/Volumes/Data/home", isLocal: false, isBrowsable: false),
        mount("/Volumes/Share", isLocal: false, isBrowsable: true),
        mount("/Volumes/Hidden", isLocal: true, isBrowsable: true),
        mount("/Volumes/Backup", isLocal: true, isBrowsable: true),
    ]

    /// What a read of `table` returned, and what it asked.
    struct Recorded {
        let snapshot: VolumeSnapshot
        /// Every path whose values were asked for, in order.
        let asked: [String]
        /// The keys asked each time.
        let keys: [Set<URLResourceKey>]
    }

    /// Reads `table`, recording every path whose values were asked for and the keys asked.
    static func read(includingSpace: Bool, failing failingPath: String? = nil) -> Recorded {
        var asked: [String] = []
        var keys: [Set<URLResourceKey>] = []
        let snapshot = VolumeReader.read(includingSpace: includingSpace, mounts: table) { url, wanted in
            asked.append(url.path(percentEncoded: false))
            keys.append(wanted)
            if url.path(percentEncoded: false) == failingPath {
                throw CocoaError(.fileReadUnknown)
            }
            var values = URLResourceValues()
            values.isHidden = url.lastPathComponent == "Hidden"
            return values
        }
        return Recorded(snapshot: snapshot, asked: asked, keys: keys)
    }

    @Test(arguments: [true, false])
    func `only local volumes Finder would show are asked anything`(includingSpace: Bool) {
        let read = Self.read(includingSpace: includingSpace)
        #expect(read.asked == ["/", "/Volumes/Hidden/", "/Volumes/Backup/"])
    }

    @Test func `a volume that is not local is listed from the table alone, with no space`() {
        let volumes = Self.read(includingSpace: true).snapshot.volumes
        #expect(volumes.map(\.mountPath.untrusted) == ["/", "/Volumes/Share", "/Volumes/Backup"])
        let share = volumes[1]
        #expect(!share.isLocal)
        #expect(share.space == nil)
        #expect(share.uuid == nil)
        #expect(share.name == .known(ObservedString("Share")))
        #expect(volumes.filter(\.isLocal).allSatisfy { $0.space != nil })
    }

    @Test func `a local volume whose root is hidden is left out, as Finder leaves it out`() {
        let paths = Self.read(includingSpace: false).snapshot.volumes.map(\.mountPath.untrusted)
        #expect(!paths.contains("/Volumes/Hidden"))
    }

    @Test func `space is asked for only when the read is for space`() {
        let space: Set<URLResourceKey> = [
            .volumeTotalCapacityKey, .volumeAvailableCapacityKey, .volumeAvailableCapacityForImportantUsageKey,
        ]
        #expect(Self.read(includingSpace: true).keys.allSatisfy { space.isSubset(of: $0) })
        #expect(Self.read(includingSpace: false).keys.allSatisfy { $0.isDisjoint(with: space) })
        #expect(Self.read(includingSpace: false).snapshot.volumes.allSatisfy { $0.space == nil })
    }

    @Test func `a local volume whose values cannot be read is listed with every figure unknown`() {
        let volumes = Self.read(includingSpace: true, failing: "/Volumes/Backup/").snapshot.volumes
        let backup = volumes.first { $0.mountPath.untrusted == "/Volumes/Backup" }
        #expect(backup?.isLocal == true)
        #expect(backup?.name == .unknown(.notReported))
        #expect(backup?.space == VolumeSnapshot.Space(total: nil, free: nil, available: nil))
    }

    @Test func `a local volume at or under the path of a mount that is not local is never asked anything`() {
        let table = [
            Self.mount("/", isLocal: true, isBrowsable: true),
            Self.mount("/Volumes/Share", isLocal: false, isBrowsable: true),
            Self.mount("/Volumes/Share/disk image", isLocal: true, isBrowsable: true),
            Self.mount("/Volumes/Share", isLocal: true, isBrowsable: true),
            Self.mount("/Volumes/Share 2", isLocal: true, isBrowsable: true),
            Self.mount("/net", isLocal: false, isBrowsable: false),
            Self.mount("/net/server/image", isLocal: true, isBrowsable: true),
        ]
        var asked: [String] = []
        let snapshot = VolumeReader.read(includingSpace: true, mounts: table) { url, _ in
            asked.append(url.path(percentEncoded: false))
            return URLResourceValues()
        }
        #expect(asked == ["/", "/Volumes/Share 2/"])
        #expect(snapshot.volumes.map(\.mountPath.untrusted) == ["/", "/Volumes/Share", "/Volumes/Share 2"])
        #expect(snapshot.volumes.map(\.isLocal) == [true, false, true])
    }

    @Test(arguments: [
        ("/Volumes/Share", "/Volumes/Share", true),
        ("/Volumes/Share/a/b", "/Volumes/Share", true),
        ("/Volumes/Share 2", "/Volumes/Share", false),
        ("/Volumes/Shared", "/Volumes/Share", false),
        ("/Volumes", "/Volumes/Share", false),
        ("/Volumes/Anything", "/", true),
        ("/Volumes/Share/", "/Volumes/Share/", true),
    ])
    func `a path is inside another only by whole components`(path: String, other: String, inside: Bool) {
        #expect(VolumeReader.isAtOrUnder(path, other) == inside)
    }

    // MARK: - This Mac

    @Test func `this Mac's table of mounts lists the startup volume as local and shown`() throws {
        let mounts = try VolumeReader.mounts()
        #expect(mounts.contains(Self.mount("/", isLocal: true, isBrowsable: true)))
    }
}
