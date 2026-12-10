// SPDX-License-Identifier: Apache-2.0

/// Why reading a DNS message stopped before it gave an answer.
enum DNSStop: Error, Equatable {
    case notUsed(DNSUnusedReason)
    case malformed(DNSMalformation)
}

/// A name read from a DNS message: its labels in lowercase, each after its length byte, without the final zero.
///
/// Two names are equal exactly when their labels are, so a dot inside a label can never make two names look alike.
struct DNSName: Equatable {
    /// The size of the header, where no name can be (RFC 1035 §4.1.1).
    static let headerBytes = 12

    /// The labels, each after its length byte, lowercased.
    private(set) var labels: [UInt8] = []

    /// Whether the name follows the name rule (`NameSourceText`) and is not the root.
    private(set) var isUsable = true

    /// The name as dotted text without a final dot.
    var text: String {
        var text: [UInt8] = []
        text.reserveCapacity(labels.count)
        var index = 0
        while index < labels.count {
            let size = Int(labels[index])
            if !text.isEmpty {
                text.append(NameSourceText.dot)
            }
            text += labels[index + 1 ..< index + 1 + size]
            index += 1 + size
        }
        return NameSourceWire.text(text)
    }

    /// Reads the name that starts at `offset`, following compression pointers (RFC 1035 §4.1.4), and moves
    /// `offset` past the name as it is written there.
    ///
    /// The part written in place may not run past `end`; if it does, the reading stops with `pastEnd`. A pointer
    /// must lead to labels that lie wholly before the run of labels it ends, and after the header, so every jump
    /// goes back and no loop can form. A name is at most 255 bytes on the wire (RFC 1035 §3.1), each label's length
    /// byte uses only the two types RFC 1035 defines, and one name follows at most
    /// `NameSourceLimits.dnsPointerJumps` pointers.
    static func read(
        _ message: Span<UInt8>,
        at offset: inout Int,
        end: Int,
        pastEnd: DNSMalformation
    ) throws(DNSStop) -> DNSName {
        var name = DNSName()
        name.labels.reserveCapacity(NameSourceLimits.nameWireBytes)
        var walk = DNSNameWalk(start: offset, end: end, pastEnd: pastEnd)
        while true {
            guard walk.limit - walk.position >= 1 else { throw .malformed(walk.failure) }
            let lengthByte = Int(message[walk.position])
            switch lengthByte >> 6 {
            case 0b00 where lengthByte == 0:
                if walk.jumps == 0 {
                    offset = walk.position + 1
                }
                name.isUsable = name.isUsable && !name.labels.isEmpty
                return name
            case 0b00:
                guard walk.limit - walk.position - 1 >= lengthByte else { throw .malformed(walk.failure) }
                try name.append(message.extracting(walk.position + 1 ..< walk.position + 1 + lengthByte))
                walk.position += 1 + lengthByte
            case 0b11:
                try walk.jump(message, offset: &offset)
            default:
                // 0b01 and 0b10 are reserved (RFC 1035 §4.1.4); 0b01 is the extended label type of RFC 6891 §5,
                // of which none is in use.
                throw .malformed(.reservedLabelType)
            }
        }
    }

    /// Adds one label, lowercased, checking the name's length on the wire with its final zero byte still to come.
    private mutating func append(_ label: Span<UInt8>) throws(DNSStop) {
        guard labels.count + 1 + label.count + 1 <= NameSourceLimits.nameWireBytes else {
            throw .malformed(.nameTooLong)
        }
        labels.append(UInt8(label.count))
        for index in 0 ..< label.count {
            let byte = NameSourceText.lowercased(label[index])
            isUsable = isUsable && NameSourceText.isNameByte(byte)
            labels.append(byte)
        }
    }
}

/// Where the reading of one name is, and how far it may go.
private struct DNSNameWalk {
    /// The next byte to read.
    var position: Int
    /// Where the run of labels being read started: the name's start, or the target of the last pointer.
    private var runStart: Int
    /// The first byte the reading may not reach.
    private(set) var limit: Int
    /// The malformation to give if the reading reaches `limit`.
    private(set) var failure: DNSMalformation
    /// The pointers followed so far.
    private(set) var jumps = 0

    init(start: Int, end: Int, pastEnd: DNSMalformation) {
        position = start
        runStart = start
        limit = end
        failure = pastEnd
    }

    /// Follows the compression pointer at `position` (RFC 1035 §4.1.4). On the first jump, `offset` is moved past
    /// the pointer, where the name ends as it is written in place.
    ///
    /// A pointer stands for a name written earlier, so the labels it leads to must lie wholly before the run of
    /// labels it ends: the target is before that run's start, and so is every byte read from there on. Each run is
    /// then before the one that pointed to it, and no byte is read twice.
    mutating func jump(_ message: Span<UInt8>, offset: inout Int) throws(DNSStop) {
        guard limit - position >= 2 else { throw .malformed(failure) }
        let target = (Int(message[position]) & 0x3F) << 8 | Int(message[position + 1])
        guard target < runStart else { throw .malformed(.pointerNotBackward) }
        guard target >= DNSName.headerBytes else { throw .malformed(.pointerIntoHeader) }
        jumps += 1
        guard jumps <= NameSourceLimits.dnsPointerJumps else { throw .malformed(.tooManyPointerJumps) }
        if jumps == 1 {
            offset = position + 2
        }
        limit = runStart
        failure = .pointerNotBackward
        position = target
        runStart = target
    }
}
