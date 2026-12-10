// SPDX-License-Identifier: Apache-2.0

/// The folders that are never a project, whatever program has one as its working directory: the root, home folders and
/// the folders macOS owns.
///
/// Whether a folder is macOS's or a home folder's is decided with ASCII letter case folded: the startup volume ignores
/// case by default, so `/users/example` is the home folder, and treating more folders as excluded claims less. A
/// project's identity is not decided here and stays the exact bytes. A provider reports folders in the case they have
/// on
/// disk (**Verify** on the test Mac, actors-and-agents §4). Nothing is read from a disk.
enum MacOSFolders {
    /// Top-level folders macOS keeps, with everything under them. `/System/Volumes/Data` is under `/System`, so a path
    /// in that form is not a project either: if a provider reports paths that way, this list is where to look.
    private static let trees = bytes(of: [
        "system", "usr", "bin", "sbin", "library", "applications", "private", "var", "etc", "dev", "cores", "tmp",
        "network",
    ])

    /// Top-level folders that are not projects themselves. What is inside them can be.
    private static let singles = bytes(of: ["home", "net", "opt"])

    /// What macOS keeps in a home folder, with everything under it.
    private static let homeTrees = bytes(of: ["library", "applications", ".trash"])

    /// What macOS makes in a home folder. The folder itself is not a project; what is inside it can be.
    private static let homeFolders = bytes(of: [
        "desktop", "documents", "downloads", "movies", "music", "pictures", "public",
    ])

    private static let users = Array("users".utf8)
    private static let shared = Array("shared".utf8)
    private static let volumes = Array("volumes".utf8)
    private static let library = Array("library".utf8)

    /// The folders in `Library` where cloud providers keep what they sync: `CloudStorage/<provider>` and
    /// `Mobile Documents/<container>`. A folder below one of those roots is a project like any other.
    private static let cloudFolders = bytes(of: ["cloudstorage", "mobile documents"])

    /// Why a folder, given by its components from the top, is not a project, or `nil` if it can be one. `home` is the
    /// components of the home folder of the account running the app.
    static func reason(for components: [[UInt8]], home: [[UInt8]]) -> NoProjectReason? {
        guard !components.isEmpty else { return .root }
        let path = components.map(folded)
        let ownHome = home.map(folded)
        if path == ownHome {
            return .home
        }
        let first = path[0]
        if trees.contains(first) || (singles.contains(first) && path.count == 1) {
            return .ownedByMacOS
        }
        if first == users, path.count <= 2 {
            return path.count == 2 && path[1] != shared ? .home : .ownedByMacOS
        }
        if first == volumes, path.count <= 2 {
            return .ownedByMacOS
        }
        let inside = homeFolders(containing: path, ownHome: ownHome).map { Array(path.dropFirst($0)) }
        return inside.contains(where: isOwnedInsideHome) ? .ownedByMacOS : nil
    }

    /// Whether a folder is a home folder: the person's own, or any account's directly under `/Users`.
    static func isHomeFolder(_ components: [[UInt8]], home: [[UInt8]]) -> Bool {
        let path = components.map(folded)
        if !home.isEmpty, path == home.map(folded) {
            return true
        }
        return path.count == 2 && path[0] == users && path[1] != shared
    }

    /// How many leading components make up each home folder that holds the folder: the person's own, and the account's
    /// folder under `/Users`.
    private static func homeFolders(containing path: [[UInt8]], ownHome: [[UInt8]]) -> [Int] {
        var lengths: [Int] = []
        if !ownHome.isEmpty, path.starts(with: ownHome) {
            lengths.append(ownHome.count)
        }
        if path.count >= 3, path[0] == users {
            lengths.append(2)
        }
        return lengths
    }

    /// Whether what lies inside a home folder, given by its components below it, is macOS's: `Library`, `Applications`
    /// and the trash with everything under them, and the folders macOS makes, but only as folders. Below the root of a
    /// cloud provider's or container's folder in `Library`, a folder is not macOS's.
    private static func isOwnedInsideHome(_ inside: [[UInt8]]) -> Bool {
        guard let name = inside.first else { return false }
        if inside.count == 1, homeFolders.contains(name) {
            return true
        }
        guard homeTrees.contains(name) else { return false }
        let isBelowCloudRoot = name == library && inside.count >= 4 && cloudFolders.contains(inside[1])
        return !isBelowCloudRoot
    }

    private static func folded(_ component: [UInt8]) -> [UInt8] {
        component.map { (UInt8(ascii: "A") ... UInt8(ascii: "Z")).contains($0) ? $0 | 0x20 : $0 }
    }

    private static func bytes(of names: [String]) -> [[UInt8]] {
        names.map { Array($0.utf8) }
    }
}
