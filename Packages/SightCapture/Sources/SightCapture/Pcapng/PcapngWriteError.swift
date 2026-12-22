// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Why the writer refused a block, or text for a new file. Each case is fixed text and carries nothing from the block.
///
/// The writer refuses only what its own reader would refuse or read back differently. A refused block adds nothing
/// to the output and leaves the writer as it was, so the next block can still be written.
public enum PcapngWriteError: Error, Sendable, Hashable, CaseIterable, PubliclyLoggable {
    /// A block other than a section header comes before the first section header.
    case noSection
    /// The block would be longer than `PcapngLimits.blockBytes`.
    case blockTooLarge
    /// The section already has `PcapngLimits.interfacesPerSection` interfaces.
    case tooManyInterfaces
    /// The packet names an interface the section has not described.
    case unknownInterface
    /// The packet has no time, and is not one a simple packet block can hold: it is not on the section's first
    /// interface, has an option, or has more or fewer bytes than that interface keeps.
    case notSimplePacket
    /// Text given for a new file has a zero character, which a reader takes as the end of the text.
    case zeroInText
    /// Text given for a new file is longer than `PcapngText.shownLimit` bytes, which a reader shows cut.
    case textTooLong
    /// An option's value is longer than the 65,535 bytes an option can hold.
    case optionTooLong
    /// The block has more than `PcapngLimits.optionsPerBlock` options.
    case tooManyOptions
    /// An option in `others` has a code this package writes from a field, or the end-of-options code.
    case reservedOptionCode
    /// An option in `others` that may appear once in a block appears again.
    case repeatedOption
    /// An option's value is one the reader would refuse or read differently: an address of the wrong family, a MAC or
    /// EUI address of the wrong length, or a hash or verdict of the wrong length for its kind.
    case badOptionValue
    /// An other block has a type this package writes itself, or one the specification reserves or forbids.
    case reservedBlockType
    /// An other block was skipped when it was read, so there is no body to write.
    case otherBlockWithoutBody
    /// An other block's body is not a whole number of four-byte words.
    case bodyNotAligned
}
