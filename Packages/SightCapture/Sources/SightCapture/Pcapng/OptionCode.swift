// SPDX-License-Identifier: Apache-2.0

/// The option codes of the specification, by block. A code not read into a field goes to a block's `others`.
enum OptionCode {
    static let endOfOptions: UInt16 = 0
    /// What the end-of-options marker takes in a block: its code and a length of zero.
    static let endOfOptionsBytes = 4
    static let comment: UInt16 = 1
    static let customTextCopyable: UInt16 = 2988
    static let customBinaryCopyable: UInt16 = 2989
    static let customText: UInt16 = 19372
    static let customBinary: UInt16 = 19373

    /// The codes every block shares, which never go to `others`.
    static let common: Set<UInt16> = [
        endOfOptions, comment, customTextCopyable, customBinaryCopyable, customText, customBinary,
    ]

    /// The code of a custom option of this kind.
    static func custom(_ option: PcapngCustomOption) -> UInt16 {
        switch (option.value, option.isCopyable) {
        case (.text, true): customTextCopyable
        case (.binary, true): customBinaryCopyable
        case (.text, false): customText
        case (.binary, false): customBinary
        }
    }

    /// The section header's options: `shb_hardware`, `shb_os` and `shb_userappl`.
    enum Section {
        static let hardware: UInt16 = 2
        static let operatingSystem: UInt16 = 3
        static let application: UInt16 = 4
        /// The codes read into fields.
        static let read: Set<UInt16> = [hardware, operatingSystem, application]
        /// The codes that may appear once in a block.
        static let once: Set<UInt16> = read
    }

    /// The interface description's options, `if_name` to `if_iana_tzname`.
    enum Interface {
        static let name: UInt16 = 2
        static let description: UInt16 = 3
        static let ipv4Address: UInt16 = 4
        static let ipv6Address: UInt16 = 5
        static let macAddress: UInt16 = 6
        static let euiAddress: UInt16 = 7
        static let speed: UInt16 = 8
        static let timestampResolution: UInt16 = 9
        /// `if_tzone`, which the specification says should not be used. It goes to `others`.
        static let timeZone: UInt16 = 10
        /// `if_filter`, whose format the specification has not finished. It goes to `others`.
        static let filter: UInt16 = 11
        static let operatingSystem: UInt16 = 12
        static let frameCheckLength: UInt16 = 13
        static let timestampOffset: UInt16 = 14
        static let hardware: UInt16 = 15
        static let transmitSpeed: UInt16 = 16
        static let receiveSpeed: UInt16 = 17
        static let timeZoneName: UInt16 = 18
        /// The codes read into fields.
        static let read: Set<UInt16> = Set(2 ... 18).subtracting([timeZone, filter])
        /// The codes that may appear once in a block: all but the addresses.
        static let once: Set<UInt16> = Set(2 ... 18).subtracting([ipv4Address, ipv6Address])
    }

    /// The enhanced packet's options, `epb_flags` to `epb_processid_threadid`.
    enum Packet {
        static let flags: UInt16 = 2
        static let hash: UInt16 = 3
        static let dropCount: UInt16 = 4
        static let packetID: UInt16 = 5
        static let queue: UInt16 = 6
        static let verdict: UInt16 = 7
        static let processThread: UInt16 = 8
        /// The codes read into fields.
        static let read: Set<UInt16> = Set(2 ... 8)
        /// The codes that may appear once in a block.
        static let once: Set<UInt16> = [flags, dropCount, packetID, queue]
    }

    /// The obsolete packet's options, `pack_flags` and `pack_hash`, which mean what the enhanced packet's do.
    enum ObsoletePacket {
        /// The codes read into fields.
        static let read: Set<UInt16> = [Packet.flags, Packet.hash]
        /// The codes that may appear once in a block.
        static let once: Set<UInt16> = [Packet.flags]
    }
}
