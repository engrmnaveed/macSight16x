// SPDX-License-Identifier: Apache-2.0

import SightNet

/// A ClientHello's handshake message and the sizes of the records that carry it, so that a test can say what the
/// parser should ask for after any prefix without asking the parser.
struct HelloInRecords {
    /// The shortest handshake message a ClientHello can be: a four-byte header and a 41-byte body (RFC 8446 §4.1.2).
    static let shortestMessageBytes = 45

    let name: String
    let message: [UInt8]
    let sizes: [Int]
    /// The records, headers and fragments.
    let bytes: [UInt8]

    /// The hello's message in one record, or in records of `fragments`' sizes and one more for what is left, as
    /// `ClientHelloBuilder.records(fragments:)` writes them.
    init(_ name: String, _ hello: ClientHelloBuilder, fragments: [Int] = []) {
        let message = hello.handshake().bytes
        var sizes: [Int] = []
        var start = 0
        for size in fragments + [message.count] where start < message.count {
            let end = min(message.count, start + size)
            sizes.append(end - start)
            start = end
        }
        self.init(name, message: message, sizes: sizes)
    }

    init(_ name: String, message: [UInt8], sizes: [Int]) {
        self.name = name
        self.message = message
        self.sizes = sizes
        bytes = Self.records(message, sizes: sizes)
    }

    /// `message` in handshake records of version 3.1, one for each of `sizes`, which must add up to its length.
    static func records(_ message: [UInt8], sizes: [Int]) -> [UInt8] {
        var bytes: [UInt8] = []
        var start = 0
        for size in sizes {
            bytes += [22, 3, 1] + ByteWriter.encode(size, width: 2) + message[start ..< start + size]
            start += size
        }
        return bytes
    }

    /// A handshake message of exactly `total` bytes, at least 45, with no extensions: a session id of one byte or
    /// none, and as many cipher suites as make up the rest.
    static func shortestMessage(_ total: Int) -> [UInt8] {
        var hello = ClientHelloBuilder()
        hello.extensions = nil
        let rest = total - shortestMessageBytes + 2
        hello.sessionID = rest % 2 == 1 ? [0x5A] : []
        hello.cipherSuites = [UInt16](repeating: 0x1301, count: rest / 2)
        return hello.handshake().bytes
    }

    /// Where a prefix ends: in which record, how much of its header and fragment has arrived, and how many message
    /// bytes the records before it carry.
    struct Place {
        var record: Int
        var before: Int
        var size: Int
        var headerArrived: Int
        var fragmentArrived: Int

        /// The message bytes that have arrived, in whole records and in this one.
        var received: Int {
            before + fragmentArrived
        }

        /// Whether the record's header has wholly arrived.
        var headerWhole: Bool {
            headerArrived == 5
        }

        /// Whether a length has partly arrived: the first byte of the record's length, or the first one or two of the
        /// handshake message's.
        var lengthPartlyArrived: Bool {
            headerArrived == 4 || received == 2 || received == 3
        }
    }

    /// Where `prefix` bytes end, or nil once the whole hello has arrived.
    func place(after prefix: Int) -> Place? {
        var position = 0
        var before = 0
        for (record, size) in sizes.enumerated() {
            let arrived = prefix - position
            if arrived < 5 {
                return Place(record: record, before: before, size: size, headerArrived: arrived, fragmentArrived: 0)
            }
            if arrived - 5 < size {
                return Place(record: record, before: before, size: size, headerArrived: 5, fragmentArrived: arrived - 5)
            }
            before += size
            position += 5 + size
        }
        return nil
    }

    /// The count the parser should give after `prefix` bytes, worked out from the layout, or nil once the hello is
    /// whole. The message's length counts once its four-byte header has arrived; before that the message is as short
    /// as a hello can be, or as long as the records whose length has arrived. A record whose length has not wholly
    /// arrived is taken to carry the rest of the message.
    func expectedCount(after prefix: Int) -> Int? {
        guard let place = place(after: prefix) else { return nil }
        let lengthKnown = place.received >= 4
        guard place.headerWhole else {
            let fewest = lengthKnown ? message.count : Self.shortestMessageBytes
            return fewest - place.before + 5 - place.headerArrived
        }
        let end = place.before + place.size
        let fewest = lengthKnown ? message.count : max(Self.shortestMessageBytes, end)
        return fewest - place.received + (fewest > end ? 5 : 0)
    }

    /// The shortest input that holds a whole hello and could start with a prefix of this hello that ends at `place`,
    /// built without the parser: the records whole so far, the rest of the record being read, and the rest of the
    /// message in one more record. Its message is this hello's once the handshake length has arrived; before that,
    /// the shortest message the records allow. It is the same for every prefix that ends in one record, on one side
    /// of the handshake length's arrival. Whether it does start with the prefix is the caller's to check: where a
    /// length has partly arrived, the bytes of it that have arrived can rule it out.
    func shortestWhole(at place: Place) -> [UInt8] {
        let message: [UInt8] = if place.received >= 4 {
            self.message
        } else if place.headerWhole {
            Self.shortestMessage(max(Self.shortestMessageBytes, place.before + place.size))
        } else {
            Self.shortestMessage(Self.shortestMessageBytes)
        }
        var sizes = Array(sizes[..<place.record])
        if place.headerWhole {
            let end = place.before + place.size
            sizes.append(place.size)
            if message.count > end {
                sizes.append(message.count - end)
            }
        } else {
            sizes.append(message.count - place.before)
        }
        return Self.records(message, sizes: sizes)
    }
}

/// What a caller that waits for the count came to: its last reading, how many times it read, and how many bytes it
/// had then.
struct CallerOutcome {
    var reading: TLSClientHelloReading
    var readings: Int
    var endedAt: Int
}

/// A caller that reads the first bytes of a connection again from the start each time, as the network filter will:
/// it starts with `first` bytes and, after each answer that asks for more, waits for that many more. It stops at a
/// definite answer, or when the count would take it past the end of `bytes`.
func followCounts(_ bytes: [UInt8], from first: Int = 1) -> CallerOutcome {
    var have = min(first, bytes.count)
    var readings = 0
    while true {
        let reading = readHello(bytes, prefix: have)
        readings += 1
        guard let count = reading.moreBytesNeeded, count >= 1, have + count <= bytes.count else {
            return CallerOutcome(reading: reading, readings: readings, endedAt: have)
        }
        have += count
    }
}
