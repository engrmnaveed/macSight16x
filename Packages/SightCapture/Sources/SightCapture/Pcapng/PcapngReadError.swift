// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Why a pcapng file could not be read further. Each case is fixed text and carries nothing from the file.
///
/// The reader stops at the first of these. The blocks it returned before it are whole and checked; how far it got is
/// the reader's `offset`, a number.
public enum PcapngReadError: Error, Sendable, Hashable, CaseIterable, PubliclyLoggable {
    /// The file does not start with a section header.
    case notPcapng
    /// The file ends with fewer bytes than the smallest block, or has no blocks at all.
    case truncated
    /// A section header's byte-order magic is not the specification's number in either byte order.
    case badByteOrderMagic
    /// A block's length is less than the smallest block, or less than its type's fixed fields.
    case blockTooShort
    /// A block's length is not a multiple of four.
    case lengthNotMultipleOfFour
    /// A block's length runs past the end of the file.
    case lengthPastEnd
    /// A block to be read is longer than `PcapngLimits.blockBytes`, or would be once written back: with the
    /// end-of-options marker its options lack, or as an enhanced packet block when it is an obsolete one.
    case blockTooLarge
    /// A block's length at its end is not the length at its start.
    case lengthsDisagree
    /// A section header states a length that is not the length of its section.
    case sectionLengthDisagrees
    /// A packet's captured length runs past the end of its block, or a simple packet block is too short for the bytes
    /// its interface keeps.
    case packetPastBlock
    /// Bytes follow a simple packet's data in its block. Readers differ on whether they belong to the packet.
    case bytesAfterPacket
    /// An option runs past the end of its block.
    case optionOverrunsBlock
    /// An option's length is wrong for its code.
    case badOptionLength
    /// An option that may appear once in a block appears again. Readers differ on which one counts.
    case repeatedOption
    /// Bytes follow the end-of-options marker inside a block.
    case bytesAfterEndOfOptions
    /// A block has more than `PcapngLimits.optionsPerBlock` options. An obsolete packet's drops count as one.
    case tooManyOptions
    /// A section describes more than `PcapngLimits.interfacesPerSection` interfaces.
    case tooManyInterfaces
    /// A packet names an interface its section has not described.
    case unknownInterface
    /// A section of a version this reader does not read could not be skipped: its stated length runs past the end
    /// or is not followed by a section header, or, with no length stated, its blocks could not be walked.
    case unreadableSection
    /// The system could not read the file.
    case readFailed
}
