// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet
import SightSampling
import Testing

/// Made-up processes, programs and sockets for the sampler's tests. Paths are under `/opt/example`, identifiers are
/// `com.example.*`, teams are invented, and addresses come from the ranges reserved for documentation. Nothing here
/// was observed on a real machine.
enum Fixture {
    /// The account the made-up person's processes run as.
    static let person: UInt32 = 501
    /// Another account, for processes outside the provider's scope.
    static let other: UInt32 = 0
    /// The stream moment of the first look.
    static let start = Date(timeIntervalSince1970: 1_796_000_000)
    /// When the made-up Mac started its first process.
    static let boot: Int64 = 1_795_000_000_000_000
    static let launchd = ProcessKey(pid: 1, startMicroseconds: boot)
    static let idBase = UUID(uuidString: "5A3F0000-0000-4000-8000-000000000000")!

    static func at(_ seconds: TimeInterval) -> Date {
        start.addingTimeInterval(seconds)
    }

    static func key(_ pid: Int32, started: Int64 = 1) -> ProcessKey {
        ProcessKey(pid: pid, startMicroseconds: boot + started * 1_000_000)
    }

    static func configuration(limit: Int = ProviderStream.openRecordLimit) -> SamplingConfiguration {
        SamplingConfiguration(personUserID: person, connectionIDBase: idBase, openRecordLimit: limit)
    }

    static func path(_ name: String) -> Observed<ObservedString> {
        .known(ObservedString("/opt/example/bin/\(name)"))
    }

    /// The facts a look reads of one of the person's processes running a program called `program`.
    static func facts(
        _ key: ProcessKey,
        parent: ProcessKey? = launchd,
        program: String = "example-tool",
        owner: UInt32 = person
    ) -> ProcessFacts {
        ProcessFacts(
            key: key,
            parent: parent.map { .known($0) } ?? .unknown(.notReported),
            ownerUserID: .known(owner),
            executablePath: path(program),
            name: .known(ObservedString(program)),
            workingDirectory: owner == person ? .known(ObservedString("/Volumes/Projects/example")) :
                .unknown(.notCovered)
        )
    }

    static func signing(_ identifier: String) -> SigningIdentity {
        SigningIdentity(
            signingIdentifier: ObservedString("com.example.\(identifier)"),
            teamIdentifier: ObservedString("EXAMPLETM1"),
            isPlatformBinary: false,
            isAdHoc: false,
            validity: .anchoredToApple
        )
    }

    static let localAddress = InternetAddress.ipv4(192, 0, 2, 7)
    static let wildcard = InternetAddress.ipv4(0, 0, 0, 0)

    static func remote(_ last: UInt8, port: UInt16 = 443) -> Endpoint {
        Endpoint(address: .ipv4(203, 0, 113, last), port: port)
    }

    /// A connected socket.
    static func connected(
        _ handle: UInt64,
        local port: UInt16 = 50000,
        to remote: Endpoint = remote(10),
        transport: Transport = .tcp
    ) -> SocketReading {
        SocketReading(
            handle: SocketHandle(handle),
            transport: transport,
            local: Endpoint(address: localAddress, port: port),
            state: .connected(remote: remote)
        )
    }

    /// A listening socket; `isDualStack` for an IPv6 one that speaks IPv4 too.
    static func listening(
        _ handle: UInt64,
        port: UInt16,
        on address: InternetAddress = wildcard,
        isDualStack: Bool = false
    ) -> SocketReading {
        SocketReading(
            handle: SocketHandle(handle),
            transport: .tcp,
            local: Endpoint(address: address, port: port),
            state: .listening,
            isDualStack: isDualStack
        )
    }

    /// A complete list of processes, every one read.
    static func list(_ facts: [ProcessFacts], complete: Bool = true) -> Result<ProcessList, ReadFailure> {
        .success(ProcessList(
            processes: facts.map { ProcessReading(pid: $0.key.pid, facts: .success($0)) },
            isComplete: complete
        ))
    }

    static func findings(
        _ facts: [ProcessFacts],
        sockets: [ProcessKey: SocketsReading] = [:],
        signing: [ProcessKey: SigningIdentity] = [:]
    ) -> LookFindings {
        // Each signature read for the program the process runs now.
        var readings: [ProcessKey: SignatureReading] = [:]
        for process in facts {
            if let identity = signing[process.key], case let .known(path) = process.executablePath {
                readings[process.key] = SignatureReading(identity: identity, path: path)
            }
        }
        var all = sockets
        for process in facts where process.ownerUserID == .known(person) && all[process.key] == nil {
            all[process.key] = .complete([])
        }
        return LookFindings(processes: list(facts), signing: readings, sockets: all)
    }
}

/// Runs a sequence of looks through a state and both audits, as a subscriber that joined before the first look sees
/// them: the opening, which is the marker alone, then every look's events.
struct Run {
    var state: SamplingState
    var processAudit: ProcessStreamAudit
    var connectionAudit: ConnectionStreamAudit
    var processEvents: [ProcessEvent] = []
    var connectionEvents: [ConnectionEvent] = []

    init(limit: Int = ProviderStream.openRecordLimit, table: ProcessTableState = ProcessTableState()) {
        state = SamplingState(configuration: Fixture.configuration(limit: limit), table: table)
        processAudit = ProcessStreamAudit(capabilities: .sampling, personUserID: Fixture.person)
        connectionAudit = ConnectionStreamAudit(capabilities: .sampling)
        for event in state.processOpening() {
            processAudit.check(event)
        }
        for event in state.connectionOpening() {
            connectionAudit.check(event)
        }
    }

    @discardableResult
    mutating func look(_ seconds: TimeInterval, _ found: LookFindings, causes: SpanCauses = []) -> LookOutcome {
        let outcome = state.look(at: Fixture.at(seconds), causes: causes, found: found)
        for event in outcome.processEvents {
            processAudit.check(event)
        }
        for event in outcome.connectionEvents {
            connectionAudit.check(event)
        }
        // A look's events never leave a run under way.
        processAudit.finish()
        connectionAudit.finish()
        processEvents += outcome.processEvents
        connectionEvents += outcome.connectionEvents
        return outcome
    }

    /// A round of the fork watch at `seconds`, through both audits.
    @discardableResult
    mutating func round(_ seconds: TimeInterval, _ found: RoundFindings) -> LookOutcome {
        let outcome = state.watchRound(at: Fixture.at(seconds), found: found)
        for event in outcome.processEvents {
            processAudit.check(event)
        }
        for event in outcome.connectionEvents {
            connectionAudit.check(event)
        }
        processAudit.finish()
        connectionAudit.finish()
        processEvents += outcome.processEvents
        connectionEvents += outcome.connectionEvents
        return outcome
    }

    var violations: [String] {
        processAudit.violations.map { "process \($0.index): \($0.rule)" }
            + connectionAudit.violations.map { "connection \($0.index): \($0.rule)" }
    }
}

extension ProcessEvent {
    /// The kind of event and the pid it reports, for short expectations.
    var summary: String {
        switch self {
        case let .appeared(process): "appeared \(process.key.pid)"
        case let .changed(process): "changed \(process.key.pid)"
        case let .exited(process): "exited \(process.key.pid)"
        case let .gap(gap): "gap \(gap.reason)"
        case .resynchronized: "resynchronized"
        case .firstPassEnded: "first pass over"
        }
    }
}

extension ConnectionEvent {
    /// The kind of event and the remote end's last byte, for short expectations.
    var summary: String {
        switch self {
        case let .appeared(connection): "appeared \(connection.remoteTail)"
        case let .updated(connection): "updated \(connection.remoteTail)"
        case let .ended(connection): "ended \(connection.remoteTail)"
        case let .gap(gap): "gap \(gap.reason)"
        case .resynchronized: "resynchronized"
        case .lookedAt: "looked"
        }
    }
}

/// A reader of a connection stream as the contract tells one to read it: events applied in stream order, the latest
/// look moved by `lookedAt` (or by the caller after each look of a pass, which sends none), and an open, sighted
/// connection's last sighting the later of its `lastSeen` and that look.
struct SightingReader {
    var open: [ConnectionID: ObservedConnection] = [:]
    var latestLook: Date?

    mutating func apply(_ events: [ConnectionEvent]) {
        for event in events {
            switch event {
            case let .appeared(connection), let .updated(connection): open[connection.id] = connection
            case let .ended(connection): open[connection.id] = nil
            case let .lookedAt(moment): latestLook = moment
            case .gap, .resynchronized: break
            }
        }
    }

    /// Each open, sighted connection, with its last sighting as the reader works it out.
    var lastSightings: [(record: ObservedConnection, sighting: Date)] {
        open.values.filter { $0.sighted == true }.map { record in
            (record, latestLook.map { max(record.lastSeen, $0) } ?? record.lastSeen)
        }
    }
}

extension ObservedConnection {
    var remoteTail: String {
        if case let .known(remote) = remote {
            return "\(remote.address.octets.last ?? 0)"
        }
        return "?"
    }
}
