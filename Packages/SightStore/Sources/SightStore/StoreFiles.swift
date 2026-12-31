// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
import SightCore

/// Every file that the store makes for a database, by name, and deleting them (store.md §18).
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

    /// The path of the folder that the data folder lies in. Each call walks it once, and it may lead through links.
    /// What is deleted is then deleted where it is.
    private let outerFolder: String

    /// The data folder's name in it.
    private let folder: String

    /// The database's name in the data folder.
    private let name: String

    /// The name of the folder in it where the database is checked. It says what it is, so the copy in there is never
    /// taken for the database.
    let checkFolder: String

    /// The name of the empty file whose locks say which copies of Sight are open over the database (`OpenCopy`).
    let lock: String

    /// The files of the database at a file URL, whether or not there are any.
    public init(of database: URL) {
        let database = database.absoluteURL
        name = database.lastPathComponent
        checkFolder = database.deletingPathExtension().lastPathComponent + " check copy"
        lock = OpenCopy.file(beside: database).lastPathComponent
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
        linkForFinder()?.kind
    }

    /// Select the link itself, including a dangling companion. Never resolve its target.
    public func linkForFinder() -> (kind: StoreLink, url: URL)? {
        guard let outer = HeldFolder(followingLinksTo: outerFolder) else { return nil }
        let url = URL(filePath: outerFolder, directoryHint: .isDirectory)
            .appending(component: folder, directoryHint: .notDirectory)
        if outer.entry(folder) == .link {
            return (.folder, url)
        }
        guard let held = HeldFolder(folder, in: outer), let leaf = linkedFile(held) else { return nil }
        return (.file, url.appending(component: leaf, directoryHint: .notDirectory))
    }

    /// Whether the folder that the data folder lies in can be opened now. Where it can't, as with its disk away,
    /// `link()` finds nothing and `delete()` fails.
    ///
    /// It changes nothing, and may be asked while the database is open.
    public func isWithinReach() -> Bool {
        HeldFolder(followingLinksTo: outerFolder) != nil
    }

    private func linkedFile(_ held: borrowing HeldFolder) -> String? {
        for file in record where held.entry(file) == .link {
            return file
        }
        return nil
    }

    // MARK: - Deleting

    /// Deletes the files, away from the caller's actor and to its end though the caller is cancelled. The database must
    /// be closed (`SightDatabase.close()`), or never have opened.
    ///
    /// **One that is still being opened is neither.** It makes files as it goes, so whoever calls this first waits for
    /// the opening to end, and then closes it.
    ///
    /// A link among them is looked for before the first is deleted. The database goes first: before that the record is
    /// whole, and after it a start finds no database, makes a new one, and SQLite throws the old log away. The lock
    /// goes last, and only once the rest is seen to be gone.
    @concurrent
    public func delete() async -> StoreDeletion {
        delete { _ in }
    }

    /// Deletes them, and calls `after` with the name of each once it is gone. `writingOut` asks the disk to write out a
    /// folder in which something went.
    func delete(
        after: (String) -> Void,
        writingOut: (borrowing HeldFolder) -> Bool = { $0.writeOut() }
    ) -> StoreDeletion {
        // Where this one can't be seen, as with the disk that it is on away, no file is seen to be gone.
        guard let outer = HeldFolder(followingLinksTo: outerFolder) else { return .failed }
        switch outer.entry(folder) {
        case .nothing: return .deleted
        case .link: return .linked(.folder)
        case .other, .unknown: return .failed
        case .folder: break
        }
        guard let held = HeldFolder(folder, in: outer) else { return .failed }
        guard linkedFile(held) == nil else { return .linked(.file) }
        guard deleteFiles(in: held, after: after, writingOut: writingOut) else { return .failed }
        return deleteFolder(in: outer, writingOut: writingOut)
    }

    /// Deletes every file on the list, the database first and the lock last, and says whether each is seen to be gone.
    private func deleteFiles(
        in held: borrowing HeldFolder,
        after: (String) -> Void,
        writingOut: (borrowing HeldFolder) -> Bool
    ) -> Bool {
        guard Self.deleteFile(name, in: held) else { return false }
        after(name)
        // What can go goes, though another can't.
        for file in record.dropFirst() where Self.deleteFile(file, in: held) {
            after(file)
        }
        let isCheckGone = deleteCheckCopy(in: held, after: after, writingOut: writingOut)
        // Looked at again, so that "deleted" is only said of what is seen to be gone.
        guard isCheckGone, !Self.isAny(of: record, in: held) else { return false }
        // The last of them: until it goes, a copy of Sight that is opened sees that this one is, and makes nothing.
        guard Self.deleteFile(lock, in: held) else { return false }
        after(lock)
        // Asked before "deleted" is said, for a Mac that loses its power right after it. The disk's answer changes
        // nothing: the files are gone for everything that looks.
        _ = writingOut(held)
        return true
    }

    /// Deletes what a check left that never finished. Says whether each of its files is seen to be gone, and their
    /// folder too, unless something else lies in it.
    private func deleteCheckCopy(
        in held: borrowing HeldFolder,
        after: (String) -> Void,
        writingOut: (borrowing HeldFolder) -> Bool
    ) -> Bool {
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
        guard !Self.isAny(of: Self.checkFiles, in: copy) else { return false }
        guard let error = held.deleteEmptyFolder(checkFolder) else { return true }
        _ = writingOut(copy)
        return error == ENOTEMPTY
    }

    /// Deletes the data folder if nothing is left in it, by its name from the folder that it lies in.
    ///
    /// Where it stays, what stands there now is looked at, since another copy of Sight can have made its files there
    /// meanwhile. One that is empty and stays holds no file of anybody's.
    private func deleteFolder(
        in outer: borrowing HeldFolder,
        writingOut: (borrowing HeldFolder) -> Bool
    ) -> StoreDeletion {
        guard outer.deleteEmptyFolder(folder) != nil else {
            _ = writingOut(outer)
            return .deleted
        }
        guard let left = HeldFolder(folder, in: outer), !Self.isAny(of: record + [lock], in: left), !hasCheckCopy(left)
        else { return .failed }
        return left.isSeenToBeEmpty() ? .deleted : .deletedButNotFolder
    }

    /// Whether a file of a check's copy is there, or can't be told not to be.
    private func hasCheckCopy(_ held: borrowing HeldFolder) -> Bool {
        switch held.entry(checkFolder) {
        case .nothing, .link, .other: return false
        case .unknown: return true
        case .folder: break
        }
        guard let copy = HeldFolder(checkFolder, in: held) else { return true }
        return Self.isAny(of: Self.checkFiles, in: copy)
    }

    /// Whether one of some names is there, or can't be told not to be.
    private static func isAny(of names: [String], in held: borrowing HeldFolder) -> Bool {
        for name in names where held.entry(name) != .nothing {
            return true
        }
        return false
    }

    private static func deleteFile(_ name: String, in held: borrowing HeldFolder) -> Bool {
        guard let error = held.deleteFile(name) else { return true }
        log.error("Could not delete a file of the database (error \(error, privacy: .public))")
        return false
    }
}
