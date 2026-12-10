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
    /// Passes over the next `count` bytes without reading them.
    mutating func skip(_ count: Int) throws(PcapngReadError)
    /// Overwrites with zeros whatever the source holds of the next `count` bytes, without reading more. For a block
    /// whose bytes must not stay in memory, such as decryption secrets.
    mutating func clear(_ count: Int)
}
