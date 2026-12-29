// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightNet

/// What a provider's latest record says of one connection, as the store keeps it, in store time.
///
/// It holds every fact of `ObservedConnection`, each that may be missing as a `FlowFact`, and `sighted`. The
/// initializer refuses what the store's CHECKs refuse: a last sighting before the first, an end before the last
/// sighting, an end inside a gap with byte counts, counts the store would read back as negative, a time that is not a
/// number, and a far end kept in part.
public struct FlowFacts: Sendable, Hashable {
    /// The connection, by the identifier its provider made. Never used again for another connection.
    public let connection: ConnectionID

    /// The provider that reported it.
    public let source: ConnectionProviderID

    /// The process that opened or accepted it.
    public let process: FlowFact<ProcessKey>

    /// The protocol it runs over. A provider always gives it. It is not known only where a stored row holds a code this
    /// version does not have, and the store writes no such facts.
    public let transport: FlowFact<Transport>

    /// The end on this Mac, or `notKept` exactly when `remote` is.
    public private(set) var local: FlowFact<Endpoint>

    /// The other end, or `notKept` when Sight chose not to store it: a browser's, by the owner's ruling on M2-07, or
    /// that of a program that could not be told from one in time.
    public private(set) var remote: FlowFact<Endpoint>

    /// Which side opened it, as the provider has it (the sampling provider infers it).
    public let direction: FlowFact<Direction>

    /// The other end's name and its source, or `notKept` exactly when `remote` is.
    public private(set) var hostName: FlowFact<ObservedHostName>

    /// How much it carried so far. Not known after an end inside a gap.
    public let bytes: FlowFact<ByteCounts>

    /// When it was first seen.
    public let firstSeen: Date

    /// Whether `firstSeen` is when it started.
    public let firstSeenIsStart: Bool

    /// When it was last seen open.
    public let lastSeen: Date

    /// How it ended, or `nil` while it is open.
    public let end: FlowEnd?

    /// Whether the provider's looks still see it: `nil` for a provider with exact times, which has no looks; `true`
    /// while the looks see it; `false` while a process holding it could not be read whole, so its last sighting ages.
    public let sighted: Bool?

    /// Makes the facts, or refuses what the store's CHECKs refuse.
    public init(
        connection: ConnectionID,
        source: ConnectionProviderID,
        process: FlowFact<ProcessKey>,
        transport: FlowFact<Transport>,
        local: FlowFact<Endpoint>,
        remote: FlowFact<Endpoint>,
        direction: FlowFact<Direction>,
        hostName: FlowFact<ObservedHostName>,
        bytes: FlowFact<ByteCounts>,
        firstSeen: Date,
        firstSeenIsStart: Bool,
        lastSeen: Date,
        end: FlowEnd?,
        sighted: Bool?
    ) throws(FlowValueRefusal) {
        try FlowTime.check(firstSeen, lastSeen)
        self.connection = connection
        self.source = source
        self.process = process
        self.transport = transport
        self.local = local
        self.remote = remote
        self.direction = direction
        self.hostName = hostName
        self.bytes = bytes
        self.firstSeen = firstSeen
        self.firstSeenIsStart = firstSeenIsStart
        self.lastSeen = lastSeen
        self.end = end
        self.sighted = sighted
        try check()
    }

    /// The facts of a provider's record, with each of its times moved into store time by `storeTime`, and `sighted`
    /// as the provider gave it beside the record. A provider's end is never inside a gap: only the store places one
    /// there.
    public init(
        _ record: ObservedConnection,
        sighted: Bool?,
        storeTime: (Date) -> Date
    ) throws(FlowValueRefusal) {
        let end = try record.end.map { end throws(FlowValueRefusal) in
            try FlowEnd(time: storeTime(end.time), isExact: end.isExact, isInsideGap: false)
        }
        try self.init(
            connection: record.id,
            source: record.source,
            process: FlowFact(record.process),
            transport: .known(record.transport),
            local: FlowFact(record.local),
            remote: FlowFact(record.remote),
            direction: FlowFact(record.direction),
            hostName: FlowFact(record.hostName),
            bytes: FlowFact(record.bytes),
            firstSeen: storeTime(record.firstSeen),
            firstSeenIsStart: record.firstSeenIsStart,
            lastSeen: storeTime(record.lastSeen),
            end: end,
            sighted: sighted
        )
    }

    /// The same facts with the far end not kept: neither end's address or port, and no host (the design note's ruling
    /// 4: this Mac's own port would tell which service a browser reached). Nothing here decides whose far ends are not
    /// kept.
    public func farEndNotKept() -> FlowFacts {
        var facts = self
        facts.remote = .unknown(.notKept)
        facts.local = .unknown(.notKept)
        facts.hostName = .unknown(.notKept)
        return facts
    }

    /// Both ends and the host, as this record gives them.
    var farEnd: FlowFarEnd {
        FlowFarEnd(remote: remote, local: local, hostName: hostName)
    }

    /// The same facts with another record's far end: the store fixes it at a connection's first record.
    func with(_ farEnd: FlowFarEnd) -> FlowFacts {
        var facts = self
        facts.remote = farEnd.remote
        facts.local = farEnd.local
        facts.hostName = farEnd.hostName
        return facts
    }

    /// Whether another record agrees with this one on everything a connection keeps from its first.
    func isSameConnection(as other: FlowFacts) -> Bool {
        connection == other.connection && source == other.source && process == other.process
            && transport == other.transport && direction == other.direction
            && firstSeen == other.firstSeen && firstSeenIsStart == other.firstSeenIsStart
    }

    /// The destination's key, from the far end and the direction (`DestinationKey.farEnd`), which a provider that only
    /// looks can but infer.
    public var destination: FlowFact<DestinationKey> {
        DestinationKey.farEnd(
            remote: remote, local: local, direction: direction, directionIsInferred: sighted != nil
        )
    }

    /// Whether the far end was not kept.
    public var isFarEndNotKept: Bool {
        remote.unknownCode == .notKept
    }

    private func check() throws(FlowValueRefusal) {
        guard lastSeen >= firstSeen else { throw .lastSeenBeforeFirstSeen }
        if let end {
            guard end.time >= lastSeen else { throw .endBeforeLastSeen }
            guard !end.isInsideGap || !bytes.isKnown else { throw .bytesWithEndInsideGap }
        }
        if case let .known(counts) = bytes {
            let largest = UInt64(Int64.max)
            guard counts.sent <= largest, counts.received <= largest else { throw .bytesTooLarge }
        }
        let notKept = [remote.unknownCode, local.unknownCode, hostName.unknownCode].map { $0 == .notKept }
        guard !notKept.contains(true) || !notKept.contains(false) else { throw .farEndPartlyKept }
        try FlowPID.check(process.value)
    }
}

extension FlowFacts: RedactedPrinting {
    /// A fixed placeholder. Addresses, ports and host names are never printed.
    public static let placeholder = "<connection facts>"
}
