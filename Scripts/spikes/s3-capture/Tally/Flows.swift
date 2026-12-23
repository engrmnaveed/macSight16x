// SPDX-License-Identifier: Apache-2.0

import S3Shared

/// One direction of one connection as it was seen: sent and received copies apart, since both are seen on loopback.
struct FlowKey: Hashable {
    var transport: Transport
    var direction: Direction
    var source: Address
    var sourcePort: UInt16
    var destination: Address
    var destinationPort: UInt16

    init(_ ends: PacketHeaders.Ends, _ direction: Direction) {
        transport = ends.transport
        self.direction = direction
        source = ends.source
        sourcePort = ends.sourcePort
        destination = ends.destination
        destinationPort = ends.destinationPort
    }

    /// The connection's end at the packet's source, and at its destination.
    var sourceEnd: EndKey {
        EndKey(transport: transport, localPort: sourcePort, remotePort: destinationPort, remote: destination)
    }

    var destinationEnd: EndKey {
        EndKey(transport: transport, localPort: destinationPort, remotePort: sourcePort, remote: source)
    }
}

/// One end of a connection, as the truth file lists it.
struct EndKey: Hashable {
    var transport: Transport
    var localPort: UInt16
    var remotePort: UInt16
    var remote: Address
}

/// What is kept of a flow: counts, in a value of fixed size.
struct Flow {
    /// How many flows the table had when this one came.
    let number: UInt32
    /// Those of the openings for which `LabelSource.ownFirst` names no program. A run counts at most
    /// `TallyOptions.mostPackets`, so 32 bits are enough.
    var openingsNotNamed: UInt32 = 0
    var packets: UInt64 = 0
    var bytes: UInt64 = 0
    var openings: UInt64 = 0
    var sequence = SequenceTracker()
    /// One for each `LabelSource`, at its `column`.
    var labels = InlineArray<6, LabelCounts>(repeating: LabelCounts())

    mutating func count(_ ends: PacketHeaders.Ends, wireLength: Int, labels found: PacketLabels) {
        packets += 1
        bytes += UInt64(max(0, wireLength))
        if ends.transport == .tcp {
            openings += ends.isOpening ? 1 : 0
            openingsNotNamed &+= ends.isOpening && !found.entries.contains { $0.source == .ownFirst } ? 1 : 0
            sequence.take(ends.sequence, length: ends.sequenceLength, isOpening: ends.isOpening)
        }
        for (source, program) in found.entries {
            labels[source.column].count(program)
        }
    }
}

/// The flows of a run, up to a limit. A packet of a flow past it is counted and not followed.
struct FlowTable {
    static let limit = 8192

    private(set) var flows: [FlowKey: Flow] = [:]
    /// Packets of flows that did not fit.
    private(set) var packetsNotFollowed: UInt64 = 0

    init() {
        // Made at its full size, so that it never grows by holding an old and a new copy at once.
        flows.reserveCapacity(Self.limit)
    }

    /// Counts a packet of a flow, and gives the flow's number; nil when it did not fit.
    @discardableResult
    mutating func count(
        _ key: FlowKey, _ ends: PacketHeaders.Ends, wireLength: Int, labels: PacketLabels
    ) -> UInt32? {
        guard let number = flows[key]?.number ?? (flows.count < Self.limit ? UInt32(flows.count) : nil) else {
            packetsNotFollowed += 1
            return nil
        }
        flows[key, default: Flow(number: number)].count(ends, wireLength: wireLength, labels: labels)
        return number
    }
}

/// Follows one direction of a TCP connection by its sequence numbers, and says which part of it was never seen.
///
/// A part that is missing when a later packet arrives is a hole. A packet that arrives out of order, or is sent again
/// because the network lost it, fills its hole; a hole still open at the end is a part the capture did not see. Up to
/// four holes are followed at once; when there are more, the smallest is counted as missing for good.
struct SequenceTracker {
    private struct Hole {
        var start: UInt32 = 0
        var length: UInt32 = 0
    }

    /// A jump larger than this, either way, is not a hole: the numbers belong to another connection.
    static let largestJump: Int32 = 1 << 28

    private var next: UInt32 = 0
    private var hasStarted = false
    private var holes = InlineArray<4, Hole>(repeating: Hole())
    private var givenUp: UInt64 = 0
    private(set) var holesOpened: UInt64 = 0
    /// Packets that brought nothing new.
    private(set) var repeats: UInt64 = 0
    /// Times the numbers jumped too far to be the same connection.
    private(set) var restarts: UInt64 = 0

    /// The bytes never seen.
    var missingBytes: UInt64 {
        var sum = givenUp
        for index in holes.indices {
            sum += UInt64(holes[index].length)
        }
        return sum
    }

    mutating func take(_ sequence: UInt32, length: UInt32, isOpening: Bool) {
        let ahead = Int32(bitPattern: sequence &- next)
        guard hasStarted, ahead != .min, abs(ahead) <= Self.largestJump, length <= UInt32(Self.largestJump) else {
            restarts += hasStarted && !isOpening ? 1 : 0
            hasStarted = true
            closeHoles()
            next = sequence &+ length
            return
        }
        if ahead > 0 {
            open(Hole(start: next, length: UInt32(ahead)))
            next = sequence &+ length
        } else {
            let isNew = Int32(bitPattern: sequence &+ length &- next) > 0
            let hasFilled = ahead < 0 && fill(from: sequence, length: length)
            if isNew {
                next = sequence &+ length
            } else if ahead < 0, !hasFilled {
                repeats += 1
            }
        }
    }

    private mutating func closeHoles() {
        givenUp = missingBytes
        holes = InlineArray(repeating: Hole())
    }

    /// Opens a hole, or makes the one that ends where it starts longer: a packet with no bytes of its own may have
    /// shown the first part already. A hole never gets longer than the largest jump, however many such packets a
    /// sender makes: past that a new one is opened. So no length here can overflow.
    private mutating func open(_ hole: Hole) {
        for index in holes.indices where holes[index].length > 0 {
            let isNext = holes[index].start &+ holes[index].length == hole.start
            if isNext, UInt64(holes[index].length) + UInt64(hole.length) <= UInt64(Self.largestJump) {
                holes[index].length += hole.length
                return
            }
        }
        holesOpened += 1
        place(hole)
    }

    /// Puts a hole in a free place, or in the smallest one's, which is then given up; or gives it up itself.
    private mutating func place(_ hole: Hole) {
        var smallest = 0
        for index in holes.indices where holes[index].length < holes[smallest].length {
            smallest = index
        }
        guard hole.length > holes[smallest].length else {
            givenUp += UInt64(hole.length)
            return
        }
        givenUp += UInt64(holes[smallest].length)
        holes[smallest] = hole
    }

    /// Takes the bytes of a packet out of the holes. True when any was in one.
    private mutating func fill(from sequence: UInt32, length: UInt32) -> Bool {
        var hasFilled = false
        for index in holes.indices where holes[index].length > 0 {
            let hole = holes[index]
            // Where the packet starts and ends, counted from the hole's start.
            let from = Int64(Int32(bitPattern: sequence &- hole.start))
            let to = from + Int64(length)
            let size = Int64(hole.length)
            guard to > 0, from < size, length > 0 else {
                continue
            }
            hasFilled = true
            let before = UInt32(max(0, from))
            let after = UInt32(max(0, size - to))
            holes[index].length = before
            if before == 0 {
                holes[index] = Hole(start: hole.start &+ (hole.length - after), length: after)
            } else if after > 0 {
                place(Hole(start: hole.start &+ (hole.length - after), length: after))
            }
        }
        return hasFilled
    }
}
