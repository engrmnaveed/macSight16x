// SPDX-License-Identifier: Apache-2.0

/// One packet: its bytes, when it was seen, and what the capture knew about it.
///
/// It comes from an enhanced packet block, which may hold all of this; from a simple packet block, which holds only
/// the bytes and the original length, of a packet on the section's first interface; or from an obsolete packet block.
/// The writer writes a packet with no time as a simple packet block and any other as an enhanced one.
///
/// The bytes are untrusted input for the decoders. The timestamp counts units of the interface's resolution since
/// 1970-01-01 00:00:00 UTC, less the interface's offset; `PcapngPacketContext` turns it into a time.
public struct PcapngPacket: Sendable, Hashable, Codable {
    /// A hash of the packet (`epb_hash`): the algorithm's number, then the hash.
    public struct Hash: Sendable, Hashable, Codable {
        /// 0 two's complement, 1 XOR, 2 CRC32, 3 MD5, 4 SHA-1, 5 Toeplitz.
        public var algorithm: UInt8
        /// The hash. CRC32 and Toeplitz hashes are 4 bytes, MD5 16 and SHA-1 20.
        public var value: PcapngBytes

        /// A hash.
        public init(algorithm: UInt8, value: PcapngBytes) {
            self.algorithm = algorithm
            self.value = value
        }

        /// The length the specification gives a hash of this algorithm, if it gives one.
        static func length(of algorithm: UInt8) -> Int? {
            switch algorithm {
            case 2, 5: 4
            case 3: 16
            case 4: 20
            default: nil
            }
        }
    }

    /// What decided the packet's fate (`epb_verdict`): the verdict's type, then its value.
    public struct Verdict: Sendable, Hashable, Codable {
        /// 0 hardware, 1 Linux eBPF TC, 2 Linux eBPF XDP. The last two have 8-byte values.
        public var type: UInt8
        /// The verdict.
        public var value: PcapngBytes

        /// A verdict.
        public init(type: UInt8, value: PcapngBytes) {
            self.type = type
            self.value = value
        }

        /// The length the specification gives a verdict of this type, if it gives one.
        static func length(of type: UInt8) -> Int? {
            switch type {
            case 1, 2: 8
            default: nil
            }
        }
    }

    /// A process and thread that could have sent or received the packet (`epb_processid_threadid`).
    ///
    /// Numbers only: the specification gives no option for a process's name. Zero means not known.
    public struct ProcessThread: Sendable, Hashable, Codable {
        /// The process identifier, or 0 if it could not be told.
        public var processID: UInt32
        /// The thread identifier, or 0 if it could not be told.
        public var threadID: UInt32

        /// A process and thread.
        public init(processID: UInt32, threadID: UInt32) {
            self.processID = processID
            self.threadID = threadID
        }
    }

    /// The number of the interface the packet was captured on, within its section.
    public var interfaceID: UInt32
    /// Units of the interface's resolution since 1970 UTC, less the interface's offset. `nil` when the file holds no
    /// time for the packet: it is a simple packet block's.
    public var timestamp: UInt64?
    /// The packet's length on the wire, as the file states it. It should be at least `data.count`, but a file may say
    /// less, and the writer writes it back as it is.
    public var originalLength: UInt32
    /// The bytes that were kept. Their count is the block's captured length.
    public var data: PcapngBytes
    /// `epb_flags`.
    public var flags: PcapngPacketFlags?
    /// `epb_hash`, in the order they appear.
    public var hashes: [Hash]
    /// `epb_dropcount`: packets lost between the one before on this interface and this one. `nil` when the file does
    /// not say, or when an obsolete packet block says that the number is not known.
    public var dropCount: UInt64?
    /// `epb_packetid`: a number that identifies the packet when it was seen on several interfaces.
    public var packetID: UInt64?
    /// `epb_queue`: the interface queue the packet was received on.
    public var queue: UInt32?
    /// `epb_verdict`, in the order they appear.
    public var verdicts: [Verdict]
    /// `epb_processid_threadid`, in the order they appear: one for each process and thread that could have sent or
    /// received the packet.
    public var processes: [ProcessThread]
    /// `opt_comment`, in the order they appear.
    public var comments: [PcapngText]
    /// Custom options, in the order they appear.
    public var custom: [PcapngCustomOption]
    /// Options this package does not interpret, in the order they appear.
    public var others: [PcapngOption]

    /// A packet.
    public init(
        interfaceID: UInt32,
        timestamp: UInt64?,
        originalLength: UInt32,
        data: PcapngBytes,
        flags: PcapngPacketFlags? = nil,
        hashes: [Hash] = [],
        dropCount: UInt64? = nil,
        packetID: UInt64? = nil,
        queue: UInt32? = nil,
        verdicts: [Verdict] = [],
        processes: [ProcessThread] = [],
        comments: [PcapngText] = [],
        custom: [PcapngCustomOption] = [],
        others: [PcapngOption] = []
    ) {
        self.interfaceID = interfaceID
        self.timestamp = timestamp
        self.originalLength = originalLength
        self.data = data
        self.flags = flags
        self.hashes = hashes
        self.dropCount = dropCount
        self.packetID = packetID
        self.queue = queue
        self.verdicts = verdicts
        self.processes = processes
        self.comments = comments
        self.custom = custom
        self.others = others
    }
}
