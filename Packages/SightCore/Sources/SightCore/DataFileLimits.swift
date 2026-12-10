// SPDX-License-Identifier: Apache-2.0

/// The most the strict reader for data files reads from one file (`DataFileReader`). Each kind of data file states
/// its own. Every limit is inclusive: a file at a limit reads, and one past it is refused.
///
/// Whatever a caller asks for, a limit below zero is held to zero, and the depth and the members of one object are
/// held to their maximums (`maximumDepth`, `maximumObjectMembers`). So, whatever the limits and whatever the file
/// holds, reading never runs out of stack, and the time and memory it takes grow in proportion to the file's size
/// and no faster. They come from the code that reads a kind of file, never from a file.
public struct DataFileLimits: Sendable, Hashable {
    /// The deepest nesting any kind of data file may allow: 64 levels. The agent registry nests five deep.
    ///
    /// A value the reader gives back is compared, taken apart and freed recursively, so its depth bounds the stack
    /// those take. On a thread with a 512 KiB stack, the smallest a thread is given, reading, comparing and freeing a
    /// value first traps at about 650 levels in a debug build and 2,250 in a release build (Apple silicon, macOS
    /// 27.2). 64 is a tenth of the first.
    public static let maximumDepth = 64

    /// The most members of one object any kind of data file may allow: 128. The agent registry's objects have nine
    /// at most.
    ///
    /// Each key is compared with every key before it in its object, so an object of n members costs n²/2
    /// comparisons. Held to 128, that is at most 64 comparisons for each key read: in a release build, a file of
    /// 1 MiB made only of objects of 128 members whose keys share a long prefix, the worst case, reads in about
    /// 135 ms, against 36 ms at 32 members, 0.9 s at 1,024 and 3 s at 4,096 (Apple silicon, macOS 27.2).
    public static let maximumObjectMembers = 128

    /// The largest file, in bytes. Its size is checked before anything else is read.
    public let fileBytes: Int

    /// The deepest nesting of objects and arrays, at most `maximumDepth`.
    public let depth: Int

    /// The longest string, in UTF-8 bytes once its escapes are read. Keys count too.
    public let stringBytes: Int

    /// The longest number, in characters.
    public let numberBytes: Int

    /// The most members one object may have, at most `maximumObjectMembers`. It bounds the check for repeated keys.
    public let objectMembers: Int

    /// Limits with these values, each below zero held to zero, and the depth and the members of one object held to
    /// their maximums.
    public init(fileBytes: Int, depth: Int, stringBytes: Int, numberBytes: Int, objectMembers: Int) {
        self.fileBytes = max(0, fileBytes)
        self.depth = min(max(0, depth), Self.maximumDepth)
        self.stringBytes = max(0, stringBytes)
        self.numberBytes = max(0, numberBytes)
        self.objectMembers = min(max(0, objectMembers), Self.maximumObjectMembers)
    }
}
