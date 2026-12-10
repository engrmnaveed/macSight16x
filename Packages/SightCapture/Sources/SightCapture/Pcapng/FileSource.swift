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

    /// Reads the bytes at `position` into the read-ahead buffer.
    private mutating func fill() throws(PcapngReadError) {
        let wanted = min(ahead.count, remaining)
        let descriptor = handle.fileDescriptor
        let offset = position
        var filled = 0
        var failed = false
        ahead.withUnsafeMutableBytes { buffer in
            while filled < wanted {
                // A slice of the buffer, so the system writes only inside it.
                let rest = UnsafeMutableRawBufferPointer(rebasing: buffer[filled ..< wanted])
                let got = pread(descriptor, rest.baseAddress, rest.count, off_t(offset + filled))
                if got > 0 {
                    filled += got
                } else if got < 0, errno == EINTR {
                    continue
                } else {
                    // An error, or the file is shorter than it was when it was opened.
                    failed = true
                    return
                }
            }
        }
        guard !failed, filled > 0 else { throw .readFailed }
        aheadStart = position
        aheadCount = filled
    }
}
