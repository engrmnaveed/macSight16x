// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Where a program outside an app lies. Compare whole path components as bytes, without following the path.
enum ProcessLocation {
    case service
    case other

    /// The writable trees under the two roots in /usr/share/firmlinks. Check again on each system release.
    private static let writable = [
        "/System/Library/Caches", "/System/Library/Assets", "/System/Library/AssetsV2",
        "/System/Library/PreinstalledAssets", "/System/Library/PreinstalledAssetsV2",
        "/System/Library/Speech", "/System/Library/CoreServices/CoreTypes.bundle/Contents/Library",
        "/usr/libexec/cups",
    ].map { Array($0.utf8) }

    init(_ path: ObservedString) {
        self = .other
        let bytes = path.untrusted.utf8
        guard !path.isTruncated, bytes.count < LibprocSystem.pathCapacity - 1,
              bytes.starts(with: "/System/Library/".utf8) || bytes.starts(with: "/usr/libexec/".utf8),
              !bytes.contains(0) else { return }
        let slash: UInt8 = 0x2F
        for part in bytes.dropFirst().split(separator: slash, omittingEmptySubsequences: false) {
            if part.isEmpty || part.elementsEqual(".".utf8) || part.elementsEqual("..".utf8) {
                return
            }
        }
        for root in Self.writable where bytes.starts(with: root) {
            if bytes.count == root.count || bytes.dropFirst(root.count).first == slash {
                return
            }
        }
        self = .service
    }
}
