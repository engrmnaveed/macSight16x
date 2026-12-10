// SPDX-License-Identifier: Apache-2.0

/// The most the strict reader for data files reads from one file (`DataFileReader`). Each kind of data file states
/// its own. Every limit is inclusive: a file at a limit reads, and one past it is refused.
///
/// Together they bound what reading costs, whatever the file holds: time and memory grow with the file's size and no
/// faster. They come from the code that reads a kind of file, never from a file.
public struct DataFileLimits: Sendable, Hashable {
    /// The largest file, in bytes. Its size is checked before anything else is read.
    public let fileBytes: Int

    /// The deepest nesting of objects and arrays. A value the reader gives back is compared, taken apart and freed
    /// recursively, so keep this small: it bounds the stack those take.
    public let depth: Int

    /// The longest string, in UTF-8 bytes once its escapes are read. Keys count too.
    public let stringBytes: Int

    /// The longest number, in characters.
    public let numberBytes: Int

    /// The most members one object may have. It bounds the check for repeated keys.
    public let objectMembers: Int

    /// Limits with these values.
    public init(fileBytes: Int, depth: Int, stringBytes: Int, numberBytes: Int, objectMembers: Int) {
        self.fileBytes = fileBytes
        self.depth = depth
        self.stringBytes = stringBytes
        self.numberBytes = numberBytes
        self.objectMembers = objectMembers
    }
}
