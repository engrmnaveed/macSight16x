// SPDX-License-Identifier: Apache-2.0

import Darwin

/// A folder held open, to look at what lies in it by name and to delete that, without ever following a link there.
///
/// Everything goes through the one open folder, so whatever becomes of its path meanwhile, nothing outside it is
/// touched. A name is one of `StoreFiles`' own and has no slash in it.
///
/// **It opens no file.** When a process closes any descriptor of a file, it loses every lock it has on that file,
/// SQLite's among them. So this may look at a database that is open.
struct HeldFolder: ~Copyable {
    /// What lies under a name.
    enum Entry {
        case nothing, link, folder, other
        /// It could not be told.
        case unknown
    }

    private static let flags = O_RDONLY | O_DIRECTORY | O_CLOEXEC

    private let descriptor: Int32

    /// Opens the folder at a path, or gives `nil` where there is none or it can't be opened. A link is followed, on the
    /// way there and at its end.
    init?(followingLinksTo path: String) {
        let descriptor = open(path, Self.flags)
        guard descriptor >= 0 else { return nil }
        self.descriptor = descriptor
    }

    /// Opens a folder in another, or gives `nil` where it is a link, no folder, or can't be opened.
    init?(_ name: String, in folder: borrowing HeldFolder) {
        let descriptor = openat(folder.descriptor, name, Self.flags | O_NOFOLLOW)
        guard descriptor >= 0 else { return nil }
        self.descriptor = descriptor
    }

    deinit {
        close(descriptor)
    }

    // MARK: - Looking

    /// What lies at a path that has no slash at its end.
    static func entry(atPath path: String) -> Entry {
        var status = stat()
        return entry(lstat(path, &status), status)
    }

    /// What lies under a name in the folder.
    borrowing func entry(_ name: String) -> Entry {
        var status = stat()
        return Self.entry(fstatat(descriptor, name, &status, AT_SYMLINK_NOFOLLOW), status)
    }

    private static func entry(_ result: Int32, _ status: stat) -> Entry {
        guard result == 0 else { return errno == ENOENT ? .nothing : .unknown }
        return switch status.st_mode & S_IFMT {
        case S_IFLNK: .link
        case S_IFDIR: .folder
        default: .other
        }
    }

    /// Whether the folder was read to its end and nothing lies in it.
    borrowing func isSeenToBeEmpty() -> Bool {
        // Of its own, since reading a folder goes on where the last reading of the same descriptor ended.
        let descriptor = openat(descriptor, ".", Self.flags)
        guard descriptor >= 0 else { return false }
        guard let stream = fdopendir(descriptor) else {
            close(descriptor)
            return false
        }
        defer { closedir(stream) }
        let dot = CChar(UInt8(ascii: "."))
        errno = 0
        while let entry = readdir(stream) {
            // The folder itself and the one above it, "." and "..", which not every file system lists.
            let length = entry.pointee.d_namlen
            let isDot = entry.pointee.d_name.0 == dot && (length == 1 || length == 2 && entry.pointee.d_name.1 == dot)
            guard isDot else { return false }
        }
        return errno == 0
    }

    // MARK: - Deleting

    /// Deletes a file, or a link as the link it is. Gives back the error, or `nil` once nothing lies there.
    borrowing func deleteFile(_ name: String) -> Int32? {
        Self.error(unlinkat(descriptor, name, 0))
    }

    /// Deletes a folder that is empty. Gives back the error, or `nil` once nothing lies there.
    borrowing func deleteEmptyFolder(_ name: String) -> Int32? {
        Self.error(unlinkat(descriptor, name, AT_REMOVEDIR))
    }

    /// Asks the disk to write out what has changed in the folder, and says whether one of the two calls was taken.
    ///
    /// Their manual pages, fcntl(2) and fsync(2), say what they do for a file and nothing of a folder. So this is a
    /// request, and "taken" is no promise.
    @discardableResult
    borrowing func writeOut() -> Bool {
        fcntl(descriptor, F_FULLFSYNC) == 0 || fsync(descriptor) == 0
    }

    private static func error(_ result: Int32) -> Int32? {
        guard result != 0 else { return nil }
        let error = errno
        return error == ENOENT ? nil : error
    }
}
