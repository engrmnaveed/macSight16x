// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
@testable import SightFlows
import SightNet

/// What a store holds of some connections, made up, with the changes a pipeline makes to it: runs that open, look and
/// end, connections that come, change and end, gaps, and the one count of all changes. Times are seconds from
/// `Clock.start`, a midnight.
struct MadeDay: Sendable {
    /// A connection's row: its number, and its record.
    struct Row: Sendable {
        let number: Int64
        var record: FlowRecord
    }

    /// Who made a connection: one of some programs, by number.
    enum Maker: Sendable, Hashable {
        case program(Int)
        /// A program inside the listed browser's bundle.
        case browser
        /// An app that is no browser: by its own program, or by the listed one that connects for a web view of its.
        case mail(webView: Bool)
        /// An app at a given location, and the program whose signature the connection has.
        case app(bundle: String, path: String, signing: FlowFact<SigningIdentity>)
        case agent(SessionRoot)
        /// An agent that was recognized by a listed browser's program.
        case browsersAgent(SessionRoot)
    }

    var rows: [ConnectionID: Row] = [:]
    var runs: [FlowRunID: FlowRunRecord] = [:]
    var intervals: [FlowRunID: Duration] = [:]
    var gaps: [FlowGapRecord] = []
    var sessions: [FlowSessionRecord] = []
    var erased: Double?
    /// By how many seconds the Mac's clock is ahead of the times in here.
    var clockAhead: Double = 0
    /// How many connections and how many runs and gaps cannot be read.
    var unreadableRows = 0
    var unreadableFrame = 0
    /// How many sessions cannot be read, and the most that are read of the day.
    var unreadableSessions = 0
    var sessionsRead = 2000
    private(set) var revision: Int64 = 0
    /// How many runs there were when Sight last started. Theirs are the first numbers.
    private(set) var runsBefore = 0

    // MARK: - Runs

    /// Sight starts again. What the last start left open has no end until this start opens its own, or later still.
    mutating func startAgain() {
        runsBefore = runs.count
    }

    /// Opens a run that has read nothing yet, of a stream whose clock may be some seconds behind.
    @discardableResult
    mutating func open(
        _ capabilities: ProviderCapabilities = .sampling,
        at time: Double,
        streamOffset: Double = 0
    ) throws -> FlowRunID {
        let id = FlowRunID(rawValue: Int64(runs.count + 1))
        let run = try FlowRun(
            capabilities: capabilities, started: Clock.at(time), streamOffset: streamOffset, offsetSettled: false
        )
        runs[id] = try FlowRunRecord(id: id, run: run, readThrough: Clock.at(time), latestLook: nil, ended: nil)
        intervals[id] = capabilities.interval
        return id
    }

    /// A run was read through a moment. If its provider looks, its latest look was then, or later when something that
    /// look saw is not stored yet.
    mutating func read(_ id: FlowRunID, through time: Double, look: Double? = nil) throws {
        let run = try record(of: id).run
        let look = Clock.at(look ?? time)
        runs[id] = try FlowRunRecord(
            id: id, run: run, readThrough: Clock.at(time), latestLook: run.hasLooks ? look : nil, ended: nil
        )
    }

    /// A run is over since some moment, which its last reading does not have to reach.
    mutating func end(_ id: FlowRunID, at time: Double) throws {
        let record = try record(of: id)
        runs[id] = try FlowRunRecord(
            id: id,
            run: record.run,
            readThrough: record.progress.readThrough,
            latestLook: record.progress.latestLook,
            ended: Clock.at(time)
        )
    }

    /// A correction of the clock moves a run.
    mutating func move(_ id: FlowRunID, by seconds: Double) throws {
        let record = try record(of: id)
        let run = record.run
        runs[id] = try FlowRunRecord(
            id: id,
            run: FlowRun(
                source: run.source, started: run.started + seconds, streamOffset: run.streamOffset + seconds,
                offsetSettled: run.offsetSettled, scope: run.scope, coverage: run.coverage,
                nameSources: run.nameSources, canEnforce: run.canEnforce
            ),
            readThrough: record.progress.readThrough + seconds,
            latestLook: record.progress.latestLook.map { $0 + seconds },
            ended: record.progress.ended.map { $0 + seconds }
        )
    }

    func record(of id: FlowRunID) throws -> FlowRunRecord {
        guard let record = runs[id] else { throw Missing() }
        return record
    }

    mutating func gap(
        _ from: Double,
        _ to: Double,
        _ reason: Observed<GapReason> = .known(.notRunning),
        of source: ConnectionProviderID = .sampling,
        in streams: [FlowStream] = FlowStream.allCases
    ) throws {
        for stream in streams {
            try gaps.append(FlowGapRecord(
                source: source, stream: stream, from: Clock.at(from), to: Clock.at(to), reason: reason
            ))
        }
    }

    // MARK: - Connections

    /// A connection by its number, which gives it its identifier.
    static func id(_ number: Int) -> ConnectionID {
        let high = UInt8(truncatingIfNeeded: number >> 8)
        let low = UInt8(truncatingIfNeeded: number)
        return ConnectionID(rawValue: UUID(uuid: (0, 0, 0, 0, 0, 0, 0x40, 0, 0x80, 0, 0, 0, 0, 0, high, low)))
    }

    /// Stores a connection that is open.
    mutating func add(
        _ number: Int,
        by maker: Maker = .program(1),
        to facts: MadeFacts = MadeFacts(),
        in run: FlowRunID,
        at time: Double
    ) throws {
        let flow = try record(of: run).run
        let made = try facts.made(Self.id(number), source: flow.source, hasLooks: flow.hasLooks, at: time)
        let isKept = !made.isFarEndNotKept
        try put(made, FlowAttribution.made(maker, account: facts.account), FlowFirstContact(
            forActor: isKept ? .known(true) : .unknown(.notKept), forMac: isKept ? .known(false) : .unknown(.notKept)
        ), in: run)
    }

    /// Changes a connection's row, in all but its number. With a maker, whose account that one runs as is told too.
    mutating func change(
        _ number: Int,
        by maker: Maker? = nil,
        account: FlowFact<FlowAccount> = .known(.person),
        _ change: (FlowFacts) throws -> FlowFacts = { $0 }
    ) throws {
        guard let row = rows[Self.id(number)] else { throw Missing() }
        let facts = try change(row.record.facts)
        let attribution = try maker.map { try FlowAttribution.made($0, account: account) } ?? row.record.attribution
        let firstContact = try facts.isFarEndNotKept
            ? FlowFirstContact(forActor: .unknown(.notKept), forMac: .unknown(.notKept)) : row.record.firstContact
        try put(facts, attribution, firstContact, in: row.record.run)
    }

    /// Ends a connection at a moment, last seen some time before.
    mutating func end(_ number: Int, lastSeen: Double, at time: Double, isInsideGap: Bool = false) throws {
        try change(number) { facts in
            let hasLooks = facts.sighted != nil
            return try facts.with(
                lastSeen: Clock.at(lastSeen),
                end: FlowEnd(time: Clock.at(time), isExact: !hasLooks && !isInsideGap, isInsideGap: isInsideGap)
            )
        }
    }

    /// The numbers of the connections of a run that are open.
    func open(in run: FlowRunID) -> [Row] {
        rows.values.filter { $0.record.run == run && $0.record.facts.end == nil }.sorted { $0.number < $1.number }
    }

    private mutating func put(
        _ facts: FlowFacts,
        _ attribution: FlowAttribution,
        _ firstContact: FlowFirstContact,
        in run: FlowRunID
    ) throws {
        revision += 1
        let id = facts.connection
        let record = try FlowRecord(
            revision: revision,
            run: run,
            facts: facts,
            actorID: ActorID(rawValue: Self.uuid(of: attribution.actor.key.payload)),
            sessionID: attribution.session.map { SessionID(rawValue: Self.uuid(of: Array("\($0.process.pid)".utf8))) },
            attribution: attribution,
            destination: facts.destination,
            firstContact: firstContact
        )
        rows[id] = Row(number: rows[id]?.number ?? Int64(rows.count + 1), record: record)
    }

    /// An identifier made from bytes, the same each time.
    static func uuid(of bytes: some Sequence<UInt8>) -> UUID {
        var hash: UInt64 = 0xCBF2_9CE4_8422_2325
        for byte in bytes {
            hash = (hash ^ UInt64(byte)) &* 0x100_0000_01B3
        }
        let parts = withUnsafeBytes(of: hash.bigEndian) { Array($0) }
        return UUID(uuid: (
            parts[0], parts[1], parts[2], parts[3], parts[4], parts[5], 0x40, parts[6], 0x80, parts[7], 0, 0, 0, 0, 0, 0
        ))
    }

    /// Something a test asked for by number that is not there.
    struct Missing: Error {}
}

extension MadeDay {
    /// The store's row of an agent's session, whose agent has the number that its connections have.
    static func row(
        of root: SessionRoot,
        id: SessionID,
        firstSeen: Double = 0,
        isStart: Bool = false,
        signing: FlowFact<SigningIdentity> = .unknown(.notReported),
        ended: Double? = nil
    ) throws -> FlowSessionRecord {
        let path = FlowFact.known(ObservedString("/opt/example/bin/example-agent"))
        return try FlowSessionRecord(
            id: id,
            actorID: ActorID(rawValue: uuid(of: ActorKey(of: .session(root)).payload)),
            outerID: nil,
            session: FlowSession(
                rootProgram: FlowRootProgram(session: root, path: path, signing: signing),
                actor: FlowActor(
                    of: .session(root), sessionKind: .agent, registryName: ObservedString("Stored Agent")
                ),
                outer: nil,
                isChainComplete: true,
                project: .absent,
                hostName: .absent,
                firstSeen: Clock.at(firstSeen),
                firstSeenIsStart: isStart,
                end: ended.map { try FlowSessionEnd(lastSeen: Clock.at($0), foundGone: Clock.at($0), isExact: true) }
            )
        )
    }
}

/// The facts of a made connection that a test may choose.
struct MadeFacts: Sendable {
    var remote: FlowFact<Endpoint> = .known(Endpoint(address: .ipv4(203, 0, 113, 7), port: 443))
    var local: FlowFact<Endpoint> = .known(Endpoint(address: .ipv4(192, 0, 2, 10), port: 51000))
    var direction: FlowFact<Direction> = .known(.outbound)
    var hostName: FlowFact<ObservedHostName>?
    var bytes: FlowFact<ByteCounts>?
    var firstSeenIsStart: Bool?
    var isFarEndKept = true
    /// Whose account the process that made it runs as.
    var account: FlowFact<FlowAccount> = .known(.person)

    /// One of some addresses, by number.
    static func address(_ number: Int, port: UInt16 = 443) -> MadeFacts {
        MadeFacts(remote: .known(Endpoint(address: .ipv4(198, 51, 100, UInt8(number)), port: port)))
    }

    static let notKept = MadeFacts(isFarEndKept: false)

    /// A connection inside this Mac to a port of its own.
    static func thisMac(port: UInt16) -> MadeFacts {
        MadeFacts(
            remote: .known(Endpoint(address: .ipv4(127, 0, 0, 1), port: port)),
            local: .known(Endpoint(address: .ipv4(127, 0, 0, 1), port: 51000))
        )
    }

    fileprivate func made(
        _ id: ConnectionID,
        source: ConnectionProviderID,
        hasLooks: Bool,
        at time: Double
    ) throws -> FlowFacts {
        let facts = try FlowFacts(
            connection: id,
            source: source,
            process: .known(FlowAttribution.process),
            transport: .known(.tcp),
            local: local,
            remote: remote,
            direction: direction,
            hostName: hostName ?? .unknown(hasLooks ? .notCovered : .notReported),
            bytes: bytes ?? (hasLooks ? .unknown(.notCovered) : .known(ByteCounts(sent: 0, received: 0))),
            firstSeen: Clock.at(time),
            firstSeenIsStart: firstSeenIsStart ?? !hasLooks,
            lastSeen: Clock.at(time),
            end: nil,
            sighted: hasLooks ? true : nil
        )
        return isFarEndKept ? facts : facts.farEndNotKept()
    }
}

extension FlowFacts {
    /// The same facts with others in some places.
    func with(
        firstSeen: Date? = nil,
        lastSeen: Date? = nil,
        end: FlowEnd? = nil,
        bytes: FlowFact<ByteCounts>? = nil,
        sighted: Bool? = nil
    ) throws -> FlowFacts {
        let bytes = end?.isInsideGap == true ? .unknown(self.sighted == nil ? .notReported : .notCovered) : bytes
        return try FlowFacts(
            connection: connection,
            source: source,
            process: process,
            transport: transport,
            local: local,
            remote: remote,
            direction: direction,
            hostName: hostName,
            bytes: bytes ?? self.bytes,
            firstSeen: firstSeen ?? self.firstSeen,
            firstSeenIsStart: firstSeenIsStart,
            lastSeen: lastSeen ?? self.lastSeen,
            end: end ?? self.end,
            sighted: sighted ?? self.sighted
        )
    }
}
