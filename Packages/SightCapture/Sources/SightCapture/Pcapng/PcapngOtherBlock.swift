// SPDX-License-Identifier: Apache-2.0

/// A block that is not a section header, an interface description or an enhanced packet.
///
/// The reader skips such a block by its length and never guesses at what it holds, unless it was asked to keep
/// blocks of that type; it never keeps a decryption secrets block. The writer writes a kept body as it is, so a
/// custom block, or a block a later version defines, can pass through without a change to any public type.
public struct PcapngOtherBlock: Sendable, Hashable, Codable {
    /// What the reader did with the block's body.
    public enum Content: Sendable, Hashable, Codable {
        /// The body, without the block's type and lengths, in its section's byte order. Untrusted bytes.
        case kept([UInt8])
        /// Skipped by its length, unread.
        case skipped(bodyLength: Int)
        /// Skipped by its length, unread, because its section's version is not one this reader reads. A section
        /// header of such a version comes as one of these, and so does every block up to the next section header.
        case inUnreadableSection(bodyLength: Int)
    }

    /// The block's type.
    public let blockType: UInt32
    /// Its body, or how long the body was if it was skipped.
    public let content: Content

    /// A block to write: its type and its body, a whole number of four-byte words.
    public init(blockType: UInt32, body: [UInt8]) {
        self.init(blockType: blockType, content: .kept(body))
    }

    init(blockType: UInt32, content: Content) {
        self.blockType = blockType
        self.content = content
    }
}
