// SPDX-License-Identifier: Apache-2.0

import Foundation

/// A regular file, read through a buffer of `PcapngLimits.readAheadBytes` with reads at an offset, so that the file
/// is never loaded whole and copies of the source do not share a file position.
struct FileSource: ByteSource {
    private let handle: FileHandle
    /// The file's size when it was opened. Bytes added later are not read.
    private let size: Int
    private(set) var position = 0
    /// Bytes read from the file, starting at offset `aheadStart`; only the first `aheadCount` are valid.
    private var storage: ReadAheadStorage
    private var aheadStart = 0
    private var aheadCount = 0

    /// A source of the file `handle` has open. `released` is a seam for tests only.
    init(handle: FileHandle, released: (@Sendable (Bool) -> Void)? = nil) throws(PcapngReadError) {
        var status = stat()
        guard fstat(handle.fileDescriptor, &status) == 0, status.st_mode & S_IFMT == S_IFREG, status.st_size >= 0
        else { throw .readFailed }
        self.handle = handle
        size = Int(status.st_size)
        storage = ReadAheadStorage(count: PcapngLimits.readAheadBytes, released: released)
    }

    var remaining: Int {
        size - position
    }

    /// The whole read-ahead buffer, stale bytes included. A seam for tests only.
    var readAheadStorage: [UInt8] {
        storage.bytes
    }

    /// The offset in the file of the read-ahead buffer's first byte, and the bytes it holds. A seam for tests only.
    var readAheadWindow: (start: Int, bytes: [UInt8]) {
        (aheadStart, Array(storage.bytes[0 ..< aheadCount]))
    }

    mutating func read(_ count: Int, appendingTo buffer: inout [UInt8]) throws(PcapngReadError) {
        guard count >= 0, count <= remaining else { throw .truncated }
        var needed = count
        while needed > 0 {
            let buffered = aheadStart + aheadCount - position
            guard buffered > 0, position >= aheadStart else {
                try fill()
                continue
            }
            let start = position - aheadStart
            let taken = min(needed, buffered)
            buffer.append(contentsOf: storage.bytes[start ..< start + taken])
            position += taken
            needed -= taken
        }
    }

    mutating func readWord() throws(PcapngReadError) -> UInt32 {
        guard remaining >= 4 else { throw .truncated }
        var word: UInt32 = 0
        for _ in 0 ..< 4 {
            // A fill reads from `position` and gives at least one byte, so the byte is in the buffer after it.
            if position < aheadStart || position >= aheadStart + aheadCount {
                try fill()
            }
            word = word << 8 | UInt32(storage.bytes[position - aheadStart])
            position += 1
        }
        return word
    }

    mutating func skip(_ count: Int) throws(PcapngReadError) {
        guard count >= 0, count <= remaining else { throw .truncated }
        position += count
    }

    /// Zeros what the read-ahead buffer holds of the file from `offset`, for `count` bytes or to the buffer's end.
    /// What lies beyond the buffer has not been read, and a later skip passes over it unread.
    mutating func clear(from offset: Int, count: Int?) {
        let end = count.map { offset + max($0, 0) } ?? Int.max
        let lower = max(offset - aheadStart, 0)
        let upper = min(end, aheadStart + aheadCount) - aheadStart
        guard lower < upper else { return }
        makeStorageUnique()
        storage.zero(lower ..< upper)
    }

    /// Zeros the whole read-ahead buffer, stale bytes included.
    mutating func clearAll() {
        makeStorageUnique()
        storage.zero(storage.bytes.indices)
    }

    /// Reads the bytes at `position` into the read-ahead buffer.
    private mutating func fill() throws(PcapngReadError) {
        makeStorageUnique()
        let wanted = min(storage.bytes.count, remaining)
        guard let filled = Self.read(handle.fileDescriptor, at: position, into: &storage.bytes, count: wanted),
              filled > 0
        else {
            throw .readFailed
        }
        aheadStart = position
        aheadCount = filled
    }

    /// Gives this source a storage of its own before it changes it, if a copy of the source shares it.
    private mutating func makeStorageUnique() {
        if !isKnownUniquelyReferenced(&storage) {
            storage = ReadAheadStorage(copying: storage)
        }
    }

    /// Reads `count` bytes of the file at `offset` into the start of `buffer`, and says how many it read; nil on an
    /// error or if the file is shorter than it was when it was opened.
    ///
    /// The one place this package uses a pointer: the system call `pread` writes through one, as the vitals sources'
    /// calls do. The bounds hold because the pointer is a slice of `buffer` from `filled` to `count`, and the caller
    /// passes a `count` no larger than the buffer, which `min` enforces again here.
    private static func read(_ descriptor: Int32, at offset: Int, into buffer: inout [UInt8], count: Int) -> Int? {
        let wanted = min(count, buffer.count)
        var filled = 0
        var failed = false
        buffer.withUnsafeMutableBytes { bytes in
            while filled < wanted {
                let rest = UnsafeMutableRawBufferPointer(rebasing: bytes[filled ..< wanted])
                let got = pread(descriptor, rest.baseAddress, rest.count, off_t(offset + filled))
                if got > 0 {
                    filled += got
                } else if got < 0, errno == EINTR {
                    continue
                } else {
                    failed = true
                    return
                }
            }
        }
        return failed ? nil : filled
    }
}
