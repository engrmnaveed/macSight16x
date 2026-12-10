// SPDX-License-Identifier: Apache-2.0

/// The folders macOS owns, which are never a project, whatever program has one as its working directory.
///
/// Paths are compared as bytes, letter case included: a provider reports the folders in the case they have on disk
/// (**Verify** on the test Mac, actors-and-agents §4). Nothing is read from a disk.
enum MacOSFolders {
    /// Top-level folders macOS keeps, with everything under them. `/System/Volumes/Data` is under `/System`, so a path
    /// in that form is not a project either: if a provider reports paths that way, this list is where to look.
    private static let trees = bytes(of: [
        "System", "usr", "bin", "sbin", "Library", "Applications", "private", "var", "etc", "dev", "cores", "tmp",
    ])

    /// Folders where accounts and disks are kept. The folder itself and each folder directly inside it are not
    /// projects: `/Users/Shared`, another account's home, a mounted disk. What a person puts inside those can be.
    private static let holders = bytes(of: ["Users", "Volumes"])

    /// What macOS keeps in a home folder, with everything under it.
    private static let homeTrees = bytes(of: ["Library", "Applications"])

    /// What macOS makes in a home folder. The folder itself is not a project; what is inside it can be.
    private static let homeFolders = bytes(of: [
        "Desktop", "Documents", "Downloads", "Movies", "Music", "Pictures", "Public",
    ])

    /// Whether a folder, given by its components from the top, is one macOS owns. `home` is the components of the home
    /// folder of the account running the app.
    static func contains(_ components: [[UInt8]], home: [[UInt8]]) -> Bool {
        guard let first = components.first else { return false }
        if trees.contains(first) {
            return true
        }
        if holders.contains(first), components.count <= 2 {
            return true
        }
        guard !home.isEmpty, components.starts(with: home) else { return false }
        let inside = components.dropFirst(home.count)
        guard let name = inside.first else { return false }
        return homeTrees.contains(name) || (inside.count == 1 && homeFolders.contains(name))
    }

    private static func bytes(of names: [String]) -> [[UInt8]] {
        names.map { Array($0.utf8) }
    }
}
