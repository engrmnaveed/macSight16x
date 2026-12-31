// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation

/// This copy of Sight among those that are open over the same database, of which only one may record (store.md §17).
///
/// Two copies that both looked would store every connection twice. So each says that it is open before it opens the
/// database, and the first has the one place that lets it record. One that comes later opens no database for as long
/// as it runs, also when the first has ended meanwhile.
///
/// Both are locks on a file beside the database that holds nothing. The system gives them back when this value goes
/// away or the copy ends, in whatever way, so a crash leaves no copy that seems to be open. The file stays.
public final class OpenCopy: Sendable {
    /// What a byte of the file stands for.
    private enum Place: off_t {
        /// Locked by the one copy that records, for itself alone.
        case recorder = 0
        /// Locked by every copy that is open, together with the others.
        case open = 1
    }

    /// How often the file is opened at the most, where it is deleted each time before it has its locks.
    static let tries = 5

    /// Whether this copy may open the database and record.
    public let mayRecord: Bool

    /// A lock on a displaced file cannot protect a removal at its former name.
    public func stillHoldsPlace(beside database: URL) -> Bool {
        mayRecord && Self.isFile(descriptor, at: Self.file(beside: database).path(percentEncoded: false))
    }

    /// The open file, which has the locks.
    let descriptor: Int32

    /// Says that this copy is open over the database at a file URL, making the folder if needed, and tries for the
    /// place of the one that records.
    ///
    /// It throws `cannotOpen` where the file cannot be made, opened or locked, or is deleted each time it tries. Then
    /// it is not known whether another copy records, so this one does not.
    public convenience init(beside database: URL) throws(StoreError) {
        try self.init(beside: database) {}
    }

    /// The same. A test says what happens each time between the opening of the file and its locks.
    init(beside database: URL, onceOpened: () -> Void) throws(StoreError) {
        let file = Self.file(beside: database)
        for _ in 0 ..< Self.tries {
            if let taken = try Self.take(file, onceOpened: onceOpened) {
                descriptor = taken.descriptor
                mayRecord = taken.mayRecord
                return
            }
        }
        throw .cannotOpen
    }

    deinit {
        Darwin.close(descriptor)
    }

    /// Whether another copy is open over the same database now, one that records or not. Where the system does not
    /// say, the answer is yes.
    public var isAnotherOpen: Bool {
        // A lock that this copy could take for itself alone is one that no other has. It is asked for and not taken.
        var lock = Self.description(of: .open, as: F_WRLCK)
        return fcntl(descriptor, F_OFD_GETLK, &lock) != 0 || lock.l_type != Int16(F_UNLCK)
    }

    /// The file whose locks say which copies are open over a database. It holds nothing.
    public static func file(beside database: URL) -> URL {
        database.deletingPathExtension().appendingPathExtension("lock")
    }

    /// Opens the file, makes it if it is not there, and takes its locks. It gives `nil` if the file was deleted
    /// meanwhile, as an uninstall does.
    private static func take(
        _ file: URL,
        onceOpened: () -> Void
    ) throws(StoreError) -> (descriptor: Int32, mayRecord: Bool)? {
        let path = file.path(percentEncoded: false)
        try SightDatabase.createIfMissing(path: path, folder: file.deletingLastPathComponent())
        // A program that this copy starts does not get the file, or the locks would stay for as long as that runs.
        let descriptor = Darwin.open(path, O_RDWR | O_CLOEXEC | O_NOFOLLOW)
        guard descriptor >= 0 else {
            guard errno == ENOENT else { throw .cannotOpen }
            return nil
        }
        onceOpened()
        do {
            guard try lock(.open, of: descriptor, as: F_RDLCK) else { throw StoreError.cannotOpen }
            let mayRecord = try lock(.recorder, of: descriptor, as: F_WRLCK)
            // The locks of a file that is not at its path any more keep no other copy from recording.
            guard isFile(descriptor, at: path) else {
                Darwin.close(descriptor)
                return nil
            }
            return (descriptor, mayRecord)
        } catch {
            Darwin.close(descriptor)
            throw .cannotOpen
        }
    }

    /// Whether the open file is the one that stands at a path now.
    private static func isFile(_ descriptor: Int32, at path: String) -> Bool {
        var opened = stat()
        var standing = stat()
        guard fstat(descriptor, &opened) == 0, lstat(path, &standing) == 0 else { return false }
        return opened.st_dev == standing.st_dev && opened.st_ino == standing.st_ino
    }

    /// Takes a lock if no other copy has one in its way, and says whether it did.
    private static func lock(_ place: Place, of descriptor: Int32, as kind: Int32) throws(StoreError) -> Bool {
        var lock = description(of: place, as: kind)
        guard fcntl(descriptor, F_OFD_SETLK, &lock) != 0 else { return true }
        guard errno == EAGAIN || errno == EACCES else { throw .cannotOpen }
        return false
    }

    private static func description(of place: Place, as kind: Int32) -> flock {
        flock(l_start: place.rawValue, l_len: 1, l_pid: 0, l_type: Int16(kind), l_whence: Int16(SEEK_SET))
    }
}
