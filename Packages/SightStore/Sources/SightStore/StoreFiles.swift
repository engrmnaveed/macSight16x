// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
import SightCore

/// Every file that the store makes for a database, by name, and deleting them (store.md §17).
///
/// **The list is closed.** A later version may add a name and never takes one off, since somebody can still have the
/// file. Each is the database's own name with a fixed ending, or fixed altogether: nothing observed is in one.
///
/// **Only what is on the list is deleted,** and the folder only once it is empty. Whatever else lies there is somebody
/// else's.
public struct StoreFiles: Sendable {
    private static let log = SightLog(.store)

    /// What SQLite adds to a database's name: the log, the memory its connections share, and the journal it writes
    /// before a new file has its log.
    static let companions = ["-wal", "-shm", "-journal"]

    /// The copy that a check reads (`SightDatabase.open(at:)`), in its own folder.
    static let checkCopy = "copy for checking.sqlite"

    /// The path of the folder that the data folder lies in. It is walked once, by each call, and may lead through links:
    /// what is deleted is then deleted where it is.
    private let outerFolder: String

    /// The data folder's name in it.
    private let folder: String

    /// The database's name in the data folder.
    private let name: String

    /// The name of the folder in it where the database is checked. It says what it is, so the copy in there is never
    /// taken for the database.
    let checkFolder: String

    /// The files of the database at a file URL, whether or not there are any.
    public init(of database: URL) {
        let database = database.absoluteURL
        name = database.lastPathComponent
        checkFolder = database.deletingPathExtension().lastPathComponent + " check copy"
        let folder = database.deletingLastPathComponent()
        self.folder = folder.lastPathComponent
        outerFolder = folder.deletingLastPathComponent().path(percentEncoded: false)
    }

    /// The database and what SQLite keeps beside it, the database first.
    var record: [String] {
        [name] + Self.companions.map { name + $0 }
    }

    /// The copy and what SQLite keeps beside it.
    static var checkFiles: [String] {
        [checkCopy] + companions.map { checkCopy + $0 }
    }

    // MARK: - Looking

    /// What of the record is a link to another place, or `nil` where nothing is seen to be. The folder that the data
    /// folder lies in may be one, which does not count.
    ///
    /// It changes nothing, and may be asked while the database is open.
    public func link() -> StoreLink? {
        guard let outer = HeldFolder(followingLinksTo: outerFolder) else { return nil }
        if outer.entry(folder) == .link {
            return .folder
        }
        guard let held = HeldFolder(folder, in: outer) else { return nil }
        return hasLink(held) ? .file : nil
    }

    private func hasLink(_ held: borrowing HeldFolder) -> Bool {
        for file in record where held.entry(file) == .link {
            return true
        }
        return false
    }

    // MARK: - Deleting

    /// Deletes the files, away from the caller's actor and to its end though the caller is cancelled. The database must
    /// be closed (`SightDatabase.close()`), or never have opened.
    ///
    /// A link among them is looked for before the first is deleted. The database goes first: before that the record is
    /// whole, and after it a start finds no database, makes a new one, and SQLite throws the old log away.
    @concurrent
    public func delete() async -> StoreDeletion {
        delete { _ in }
    }

    /// Deletes them, and calls `after` with the name of each once it is gone.
    func delete(after: (String) -> Void) -> StoreDeletion {
        // Where this one can't be seen, as with the disk that it is on away, no file is seen to be gone.
        guard let outer = HeldFolder(followingLinksTo: outerFolder) else { return .failed }
        switch outer.entry(folder) {
        case .nothing: return .deleted
        case .link: return .linked(.folder)
        case .other, .unknown: return .failed
        case .folder: break
        }
        guard let held = HeldFolder(folder, in: outer) else { return .failed }
        guard !hasLink(held) else { return .linked(.file) }
        guard Self.deleteFile(name, in: held) else { return .failed }
        after(name)
        // What can go goes, though another can't.
        for file in record.dropFirst() where Self.deleteFile(file, in: held) {
            after(file)
        }
        let isCheckGone = deleteCheckCopy(in: held, after: after)
        // Looked at again, so that "deleted" is only said of what is seen to be gone.
        for file in record where held.entry(file) != .nothing {
            return .failed
        }
        guard isCheckGone else { return .failed }
        return deleteFolder()
    }

    /// Deletes what a check left that never finished. Says whether each of its files is seen to be gone, and their
    /// folder too, unless something else lies in it.
    private func deleteCheckCopy(in held: borrowing HeldFolder, after: (String) -> Void) -> Bool {
        switch held.entry(checkFolder) {
        case .nothing, .other: return true
        case .unknown: return false
        // The store never works through this one: a check first deletes the link.
        case .link: return Self.deleteFile(checkFolder, in: held)
        case .folder: break
        }
        guard let copy = HeldFolder(checkFolder, in: held) else { return false }
        for file in Self.checkFiles where Self.deleteFile(file, in: copy) {
            after(file)
        }
        for file in Self.checkFiles where copy.entry(file) != .nothing {
            return false
        }
        let error = held.deleteEmptyFolder(checkFolder)
        return error == nil || error == ENOTEMPTY
    }

    /// Deletes the data folder if nothing is left in it. One that is empty and stays holds no file of anybody's.
    private func deleteFolder() -> StoreDeletion {
        let folder = outerFolder + "/" + folder
        if rmdir(folder) == 0 || errno == ENOENT {
            return .deleted
        }
        do {
            let left = try FileManager.default.contentsOfDirectory(atPath: folder)
            return left.isEmpty ? .deleted : .deletedButNotFolder
        } catch {
            return .deletedButNotFolder
        }
    }

    private static func deleteFile(_ name: String, in held: borrowing HeldFolder) -> Bool {
        guard let error = held.deleteFile(name) else { return true }
        log.error("Could not delete a file of the database (error \(error, privacy: .public))")
        return false
    }
}
