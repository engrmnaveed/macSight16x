// SPDX-License-Identifier: Apache-2.0

import Darwin

/// What reading a fixed file came to: whether it opened, whether it held exactly its fixed text, and the error number.
struct FixedRead: Sendable, Equatable {
    var opened = false
    var matched = false
    var error: Int32 = 0
}

/// One of the lab tool's own files: a fixed path, and one fixed sentence that is no secret. No symbolic link is
/// followed anywhere in the path, and a file that does not hold the sentence is somebody else's: never written over,
/// never removed.
struct FixedFile: Sendable, Equatable {
    let path: String
    let text: String

    /// Makes the file. One that is there already with the fixed text is left as it is. Returns 0 or an error number.
    func make() -> Int32 {
        let descriptor = Darwin.open(path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW_ANY | O_CLOEXEC, 0o644)
        guard descriptor >= 0 else {
            let error = errno
            return error == EEXIST && read().matched ? 0 : error
        }
        let bytes = Array(text.utf8)
        let written = Darwin.write(descriptor, bytes, bytes.count)
        let error = written < 0 ? errno : 0
        guard Darwin.close(descriptor) == 0 else {
            return errno
        }
        return written == bytes.count ? 0 : (error == 0 ? EIO : error)
    }

    /// Opens the file once for reading and compares what it holds with the fixed text.
    func read() -> FixedRead {
        let descriptor = Darwin.open(path, O_RDONLY | O_NOFOLLOW_ANY | O_CLOEXEC)
        guard descriptor >= 0 else {
            return FixedRead(error: errno)
        }
        defer { Darwin.close(descriptor) }
        let expected = Array(text.utf8)
        // One byte more than the text, so that a longer file does not match.
        var bytes = [UInt8](repeating: 0, count: expected.count + 1)
        let count = Darwin.read(descriptor, &bytes, bytes.count)
        guard count >= 0 else {
            return FixedRead(opened: true, error: errno)
        }
        return FixedRead(opened: true, matched: Array(bytes.prefix(count)) == expected)
    }

    /// Opens the file once, for reading or for writing, and closes it: it neither reads nor writes. Returns 0 or an
    /// error number.
    func openOnly(forWriting: Bool) -> Int32 {
        let descriptor = Darwin.open(path, (forWriting ? O_WRONLY : O_RDONLY) | O_NOFOLLOW_ANY | O_CLOEXEC)
        guard descriptor >= 0 else {
            return errno
        }
        return Darwin.close(descriptor) == 0 ? 0 : errno
    }

    /// Removes the file if it holds the fixed text. One that is not there counts as removed. Returns 0 or an error
    /// number.
    func remove() -> Int32 {
        let found = read()
        guard found.matched else {
            return found.error == ENOENT ? 0 : (found.error == 0 ? EFTYPE : found.error)
        }
        return Darwin.unlink(path) == 0 ? 0 : errno
    }
}

/// The decoy folder: three files of fixed text that the watch list names and nothing else on the Mac uses.
struct DecoyFolder: Sendable, Equatable {
    /// The folder, as the watch list has it but for its final slash (`Shared/WatchList.swift`; test-lab holds the two
    /// together).
    static let standard = DecoyFolder(path: "/Users/Shared/S6-decoys")
    static let text = "Spike S6: a decoy. It holds this sentence and nothing else.\n"

    let path: String

    var files: [FixedFile] {
        ["decoy-1.txt", "decoy-2.txt", "decoy-3.txt"].map { FixedFile(path: path + "/" + $0, text: Self.text) }
    }

    /// Makes the folder and its files. A folder that is there already must be a folder of this account's that no other
    /// may write in.
    func make() -> LabOutcome {
        if mkdir(path, 0o755) != 0 {
            let error = errno
            guard error == EEXIST, isOwn else {
                return .counted(planned: files.count, done: 0, error: error)
            }
        }
        return each { $0.make() }
    }

    /// Opens every file `times` times for reading and `times` times for writing.
    func openEach(times: Int) -> LabOutcome {
        var reads = 0
        var writes = 0
        var last: Int32 = 0
        for file in files {
            for _ in 0 ..< times {
                let read = file.openOnly(forWriting: false)
                let write = file.openOnly(forWriting: true)
                reads += read == 0 ? 1 : 0
                writes += write == 0 ? 1 : 0
                last = write != 0 ? write : (read != 0 ? read : last)
            }
        }
        var outcome = LabOutcome.counted(planned: files.count * times * 2, done: reads + writes, error: last)
        outcome.measures[.reads] = Int64(reads)
        outcome.measures[.writes] = Int64(writes)
        return outcome
    }

    /// Opens the first file `opens` times for reading, stopping at the first refusal.
    func openFirst(opens: Int) -> LabOutcome {
        guard let file = files.first else {
            return .counted(planned: opens, done: 0, error: ENOENT)
        }
        for done in 0 ..< opens {
            let error = file.openOnly(forWriting: false)
            if error != 0 {
                return .counted(planned: opens, done: done, error: error)
            }
        }
        return .counted(planned: opens, done: opens, error: 0)
    }

    /// Removes the files that hold the fixed text, then the folder, which the system refuses while anything else is in
    /// it. A folder that is not there counts as removed.
    func remove() -> LabOutcome {
        var outcome = each { $0.remove() }
        guard outcome.complete, rmdir(path) != 0, errno != ENOENT else {
            return outcome
        }
        outcome.measures[.error] = Int64(errno)
        outcome.complete = false
        return outcome
    }

    private func each(_ work: (FixedFile) -> Int32) -> LabOutcome {
        let errors = files.map(work)
        let done = errors.count { $0 == 0 }
        return .counted(planned: files.count, done: done, error: errors.last { $0 != 0 } ?? 0)
    }

    /// Whether the path is a folder, not a link, of this account's, that no group or other account may write in.
    private var isOwn: Bool {
        var status = stat()
        return lstat(path, &status) == 0 && status.st_mode & S_IFMT == S_IFDIR && status.st_uid == getuid()
            && status.st_mode & (S_IWGRP | S_IWOTH) == 0
    }
}

/// The one file of fixed text in the test account's Documents folder, for the question of what a child inherits.
enum FixedDocument {
    static let name = "S6-fixed-text.txt"
    static let text = "Spike S6: a fixed text. It holds this sentence and nothing else.\n"

    static func file(home: String) -> FixedFile {
        FixedFile(path: home + "/Documents/" + name, text: text)
    }
}
