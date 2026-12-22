// SPDX-License-Identifier: Apache-2.0

/// Where the reader's bytes come from: an array in memory, or a file read a piece at a time.
///
/// The reader checks every count against `remaining` before it asks; each source checks again, so that a mistake in
/// the reader fails as `truncated` instead of reading past the end.
protocol ByteSource: Sendable {
    /// How many bytes are left.
    var remaining: Int { get }
    /// How many bytes have been read or skipped.
    var position: Int { get }
    /// Appends the next `count` bytes to `buffer`.
    mutating func read(_ count: Int, appendingTo buffer: inout [UInt8]) throws(PcapngReadError)
    /// The next four bytes as they are in the file, as a number with the first byte the most significant. For the
    /// length that closes a skipped block: it needs no buffer, and with blocks of twelve bytes that shows.
    mutating func readWord() throws(PcapngReadError) -> UInt32
    /// Passes over the next `count` bytes without reading them.
    mutating func skip(_ count: Int) throws(PcapngReadError)
    /// Overwrites with zeros whatever the source has read of the file from `offset`, for `count` bytes, or to the end
    /// of what it holds when `count` is nil, without reading more. For decryption secrets.
    mutating func clear(from offset: Int, count: Int?)
    /// Overwrites with zeros all the source holds of the file, for when reading stops.
    mutating func clearAll()
}
