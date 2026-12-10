// SPDX-License-Identifier: Apache-2.0

import Foundation

/// A regular file, read through a buffer of `PcapngLimits.readAheadBytes` with reads at an offset, so that the file
/// is never loaded whole and copies of the source do not share a file position.
struct FileSource: ByteSource {
    private let handle: FileHandle
    /// The file's size when it was opened. Bytes added later are not read.
    private let size: Int
    private(set) var position = 0
    /// Bytes read from the file ahead of `position`, starting at `aheadStart`; only the first `aheadCount` are valid.
    private var ahead: [UInt8]
    private var aheadStart = 0
    private var aheadCount = 0

    init(handle: FileHandle) throws(PcapngReadError) {
        var status = stat()
        guard fstat(handle.fileDescriptor, &status) == 0, status.st_mode & S_IFMT == S_IFREG, status.st_size >= 0
        else { throw .readFailed }
        self.handle = handle
        size = Int(status.st_size)
        ahead = [UInt8](repeating: 0, count: PcapngLimits.readAheadBytes)
    }

    var remaining: Int {
        size - position
    }

    /// The whole read-ahead buffer, stale bytes included. A seam for tests only.
    var readAheadStorage: [UInt8] {
        ahead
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
            buffer.append(contentsOf: ahead[start ..< start + taken])
            position += taken
            needed -= taken
        }
    }

    mutating func skip(_ count: Int) throws(PcapngReadError) {
        guard count >= 0, count <= remaining else { throw .truncated }
        position += count
    }

    /// Zeros the bytes of the read-ahead buffer from `position` for `count` bytes, as far as the buffer holds them.
    /// What lies beyond the buffer has not been read, and a later skip passes over it unread.
    mutating func clear(_ count: Int) {
        let start = max(position - aheadStart, 0)
        let end = min(position - aheadStart + max(count, 0), aheadCount)
        guard start < end else { return }
        ahead.replaceSubrange(start ..< end, with: repeatElement(0, count: end - start))
    }

    /// Reads the bytes at `position` into the read-ahead buffer.
    private mutating func fill() throws(PcapngReadError) {
        let wanted = min(ahead.count, remaining)
        guard let filled = Self.read(handle.fileDescriptor, at: position, into: &ahead, count: wanted),
              filled > 0
        else {
            throw .readFailed
        }
        aheadStart = position
        aheadCount = filled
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
