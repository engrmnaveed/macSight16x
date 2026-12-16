// SPDX-License-Identifier: Apache-2.0

// What a process's executable path tells the spike, without the path: the bucket it falls in and a few fixed shapes.
// The path is compared with the fixed strings below and forgotten. No path or part of one is stored, reported or
// logged; only these cases and Booleans leave the comparison. The one exception is the last component of a path in the
// `chrome` bucket, the program's file name, which the background reader takes separately (ProgramNames.swift).

/// The bucket of an executable path and its shapes.
struct PathClass: Sendable, Equatable {
    var bucket: PathBucket
    var shapes = PathShapes()
    /// Where the program's name is in the table of the named bucket's programs (`ProgramNames`): set by the background
    /// reader when it confirms the process, so that the caches carry it; `unnamed` for any other bucket.
    var program = ProgramSlot.unnamed

    /// The class of an executable path given as its bytes.
    static func of(_ path: UnsafeBufferPointer<UInt8>) -> PathClass {
        PathClass(bucket: PathBucket.classify(path), shapes: PathShapes.of(path))
    }
}

/// Three fixed shape tests on a path under `/System/`, so that a report can say where WebKit's processes are whatever
/// the bucket table makes of them (ruling D2). They are counted in every bucket. Under `/System/`, a path that matches
/// no more specific entry of the table falls to its `/System/` catch-all, the `otherApple` bucket; there the cryptex
/// and process-name counts say how many of those flows look like WebKit's. The framework count is always zero there,
/// since the WebKit rule takes every path that holds `/WebKit.framework/` first. A path outside `/System/` has no
/// shape.
struct PathShapes: Sendable, Equatable {
    /// The path starts with `/System/`.
    var underSystem = false
    /// Under `/System/`, and holds `/WebKit.framework/`.
    var webKitFramework = false
    /// Under `/System/`, and holds `/Cryptexes/`.
    var cryptexes = false
    /// Under `/System/`, and its last component begins `com.apple.WebKit.`.
    var webKitProcessName = false

    static let systemFolder = "/System/"
    static let webKitFrameworkText = "/WebKit.framework/"
    static let cryptexesText = "/Cryptexes/"
    static let webKitProcessPrefix = "com.apple.WebKit."

    /// The shapes of an executable path given as its bytes.
    static func of(_ path: UnsafeBufferPointer<UInt8>) -> PathShapes {
        guard path.starts(with: systemFolder.utf8) else {
            return PathShapes()
        }
        return PathShapes(
            underSystem: true,
            webKitFramework: PathText.contains(webKitFrameworkText.utf8, in: path),
            cryptexes: PathText.contains(cryptexesText.utf8, in: path),
            webKitProcessName: PathText.lastComponent(of: path).starts(with: webKitProcessPrefix.utf8)
        )
    }
}

/// Comparisons of a path's bytes with fixed text. Each reads the path in place, within its bounds, and allocates
/// nothing.
enum PathText {
    /// Whether the path holds the text anywhere.
    static func contains(_ text: String.UTF8View, in path: UnsafeBufferPointer<UInt8>) -> Bool {
        let length = text.count
        guard length > 0 else {
            return true
        }
        guard let first = text.first, length <= path.count else {
            return false
        }
        var start = 0
        while start + length <= path.count {
            if path[start] == first, path[start ..< start + length].elementsEqual(text) {
                return true
            }
            start += 1
        }
        return false
    }

    /// The bytes after the path's last slash: the whole path when it has none, nothing when it ends with one.
    static func lastComponent(of path: UnsafeBufferPointer<UInt8>) -> Slice<UnsafeBufferPointer<UInt8>> {
        guard let slash = path.lastIndex(of: UInt8(ascii: "/")) else {
            return path[...]
        }
        return path[(slash + 1)...]
    }
}
