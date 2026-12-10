// SPDX-License-Identifier: Apache-2.0

/// A block that is not a section header, an interface description or an enhanced packet.
///
/// The reader skips such a block by its length and never guesses at what it holds, unless it was asked to keep
/// blocks of that type. It never keeps a block type the writer may not write, such as decryption secrets. The writer
/// writes a kept body as it is, so a custom block, or a block a later version defines, can pass through without a
/// change to any public type. A custom block that says not to copy it (type 0x40000BAD), read from a file, is never
/// carried into a rewrite (the draft, section 3.5.1): the reader marks it, and the writer leaves it out.
public struct PcapngOtherBlock: Sendable, Hashable, Codable {
    /// What the reader did with the block's body.
    public enum Content: Sendable, Hashable, Codable {
        /// The body, without the block's type and lengths, in its section's byte order. Untrusted bytes.
        case kept(PcapngBytes)
        /// Skipped by its length, unread.
        case skipped(bodyLength: Int)
        /// Skipped by its length, unread, because its section's version is not one this reader reads. A section
        /// header of such a version comes as one of these, and so does every block up to the next section header
        /// when the header does not state the section's length.
        case inUnreadableSection(bodyLength: Int)
    }

    /// The block's type.
    public let blockType: UInt32
    /// Its body, or how long the body was if it was skipped.
    public let content: Content
    /// Whether the block was read from a file and says not to copy it, so that the writer leaves it out.
    public let isLeftOutOfRewrites: Bool

    /// A block to write: its type and its body, a whole number of four-byte words.
    public init(blockType: UInt32, body: PcapngBytes) {
        self.init(blockType: blockType, content: .kept(body))
    }

    /// A block as the reader met it. A kept custom block that says not to copy it is marked to be left out.
    init(blockType: UInt32, content: Content, fromFile: Bool = false) {
        self.blockType = blockType
        self.content = content
        isLeftOutOfRewrites = fromFile && blockType == BlockType.customNotCopyable
    }
}
