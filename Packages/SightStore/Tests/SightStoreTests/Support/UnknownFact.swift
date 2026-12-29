// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
@testable import SightFlows
import SightNet
@testable import SightStore
import Testing

/// Connections that are stored side by side, each with an actor and a process of its own, so that what is changed for
/// one changes nothing of another. A case's number is its row's.
enum StoredFlow: UInt8, CaseIterable, Sendable {
    /// Of an agent's session, by the provider that is told of each connection. Every fact is known, and it is over.
    case agents = 1
    /// Of an app, by the provider that looks.
    case apps
    /// Of a browser, so that its far end is not kept.
    case browsers
    /// Of an app, to a port of this Mac.
    case thisMac
    /// Of a program that is of no app and in no session.
    case macOS

    func made() throws -> MadeFlow {
        let process = try Made.process(4240 + Int32(rawValue))
        switch self {
        case .agents:
            let agent = try Made.agent(process: process, registryName: ObservedString("Example Agent"))
            var flow = try MadeFlow.exact(rawValue, agent)
            flow.lastSeen = 9
            flow.end = try FlowEnd(time: Made.time(9.5), isExact: true, isInsideGap: false)
            return flow
        case .apps:
            return try MadeFlow.seen(rawValue, at: 5, to: 8, Made.app(process: process))
        case .browsers:
            return try MadeFlow.seen(rawValue, at: 5, to: 9, Made.app("/Applications/Browser.app", process: process))
        case .thisMac:
            var flow = try MadeFlow.seen(rawValue, at: 5, Made.app("/Applications/Other.app", process: process))
            flow.remote = .known(Endpoint(address: .ipv4(127, 0, 0, 1), port: 8080))
            flow.local = .known(Endpoint(address: .ipv4(127, 0, 0, 1), port: 50000))
            return flow
        case .macOS:
            return try MadeFlow.seen(rawValue, at: 5, to: 10, Made.attribution(of: .system, process: process))
        }
    }

    /// A store that has all of them, with first contacts that are known, read through a minute.
    static func stored() async throws -> FlowStoreFixture {
        let fixture = try await FlowStoreFixture.make()
        try await fixture.ageContactHistory()
        // The run that the history is of is over, or a page would wait for it.
        let earlier = try #require(try await fixture.store.latestRun(of: .sampling))
        try await fixture.store.write(FlowBatch(
            runs: [FlowRunProgress(
                run: earlier.id, of: earlier.run, readThrough: Made.time(-1), latestLook: nil, ended: Made.time(-1)
            )],
            changes: allCases.map { flow in
                try flow.made().opened(
                    flow == .agents ? fixture.exact : fixture.looks, farEndNotKept: flow == .browsers
                )
            }
        ))
        try await fixture.look(at: 60)
        return fixture
    }

    /// Where the row is that holds a column: the connection's own, or one that it names.
    func row(in table: String) -> String {
        table == "flow" ? "id = \(rawValue)" : "id = (SELECT \(table) FROM flow WHERE id = \(rawValue))"
    }
}

/// A code no version that runs knows, in one column of what is stored of a connection, and what is then read.
struct UnknownFact: CustomTestStringConvertible, Sendable {
    /// A connection as a reader gets it, as it was written until a case changes it.
    struct Read {
        var flow: MadeFlow
        var who: Who
        var firstContact: FlowFirstContact
        var isFarEndKept: Bool

        init(_ record: FlowRecord, of flow: StoredFlow) throws {
            self.flow = try flow.made()
            who = Who(record.attribution)
            firstContact = record.firstContact
            isFarEndKept = flow != .browsers
        }

        /// The record, with what the store mints as it was.
        func record(as before: FlowRecord) throws -> FlowRecord {
            var flow = flow
            flow.attribution = try who.attribution()
            let facts = try isFarEndKept ? flow.facts() : flow.facts().farEndNotKept()
            return try FlowRecord(
                revision: before.revision, run: before.run, facts: facts, actorID: before.actorID,
                sessionID: before.sessionID, attribution: flow.attribution, destination: facts.destination,
                firstContact: firstContact
            )
        }
    }

    let flow: StoredFlow
    /// The column that holds the code, with its table.
    let column: String
    /// What changes the row.
    let testDescription: String
    let change: @Sendable (inout Read) throws -> Void

    /// One case for each code. `beside` is what else has to change for the code to be all that is wrong with the row.
    static func of(
        _ flow: StoredFlow,
        _ column: String,
        _ codes: [Int] = [99, -1],
        beside: String = "",
        _ change: @escaping @Sendable (inout Read) throws -> Void = { _ in }
    ) -> [UnknownFact] {
        let parts = column.split(separator: ".").map(String.init)
        return codes.map { code in
            UnknownFact(
                flow: flow, column: column,
                testDescription: "UPDATE \(parts[0]) SET \(parts[1]) = \(code)\(beside.isEmpty ? "" : ", " + beside) "
                    + "WHERE " + flow.row(in: parts[0]),
                change: change
            )
        }
    }
}

/// Who made a connection, to change one part at a time.
struct Who {
    var process: FlowProcess?
    var actor: FlowActor
    var rootProgram: FlowRootProgram?
    var strength: AttributionStrength
    var chainComplete: Bool?
    var rootRunning: FlowFact<Bool>?
    var joinFlags: JoinFlags
    var tool: FlowTool

    init(_ attribution: FlowAttribution) {
        process = attribution.process
        actor = attribution.actor
        rootProgram = attribution.rootProgram
        strength = attribution.strength
        chainComplete = attribution.chainComplete
        rootRunning = attribution.rootRunning
        joinFlags = attribution.joinFlags
        tool = attribution.tool
    }

    func attribution() throws -> FlowAttribution {
        try FlowAttribution(
            process: process, actor: actor, rootProgram: rootProgram, strength: strength,
            chainComplete: chainComplete, rootRunning: rootRunning, joinFlags: joinFlags, tool: tool
        )
    }
}

extension FlowProcess {
    /// The same process with other facts in some places.
    func with(
        path: FlowFact<ObservedString>? = nil,
        name: FlowFact<ObservedString>? = nil,
        signing: FlowFact<SigningIdentity>? = nil,
        parent: FlowFact<ProcessKey>? = nil,
        account: FlowFact<FlowAccount>? = nil
    ) throws -> FlowProcess {
        try FlowProcess(
            key: key, path: path ?? self.path, name: name ?? self.name, signing: signing ?? self.signing,
            parent: parent ?? self.parent, account: account ?? self.account
        )
    }
}

extension Made {
    /// A session whose row does not say by what kind of rule its agent was recognized: the weaker kind stands in its
    /// root, and nobody is told that it was that one.
    static func ruleNotKnown(_ program: FlowRootProgram) -> FlowRootProgram {
        var session = program.session
        session.rule = .executablePath
        return FlowRootProgram(session: session, path: program.path, signing: program.signing, isRuleKnown: false)
    }
}

// MARK: - Every place a connection's facts are read from

extension UnknownFact {
    static let all = [ofConnections, ofFarEnds, ofJoins, ofProcesses, ofSessions, ofActors].joined().flatMap(\.self)

    /// What a session's row has for a program whose signature is not known.
    static let withoutRootSigning = ["signing_id", "team_id", "platform", "ad_hoc", "validity"]
        .map { "root_\($0) = NULL" }.joined(separator: ", ")

    private static let ofConnections: [[UnknownFact]] = [
        of(.agents, "flow.transport", Array(3 ... 7) + [99, -1]) { $0.flow.transport = .unknown(.notReported) },
        of(.agents, "flow.host_source", Array(3 ... 7) + [99, -1]) { $0.flow.hostName = .unknown(.notReported) },
        of(.agents, "flow.host_unknown", beside: "host = NULL, host_truncated = 0, host_source = NULL") {
            $0.flow.hostName = .unknown(.notReported)
        },
        of(.agents, "flow.bytes_unknown", beside: "bytes_sent = NULL, bytes_received = NULL") {
            $0.flow.bytes = .unknown(.notReported)
        },
        of(.agents, "flow.direction") { $0.flow.direction = .unknown(.notReported) },
        of(.agents, "flow.direction_unknown", beside: "direction = NULL") {
            $0.flow.direction = .unknown(.notReported)
        },
        of(.apps, "flow.process_unknown", beside: "process = NULL") {
            $0.flow.process = .unknown(.notReported)
            $0.who.process = nil
        },
        // The provider that looks can know neither, and the record still agrees with that.
        of(.apps, "flow.host_unknown"), of(.apps, "flow.bytes_unknown"),
    ]

    private static let ofFarEnds: [[UnknownFact]] = [
        of(.agents, "flow.local_unknown", beside: "local_address = NULL, local_port = NULL") {
            $0.flow.local = .unknown(.notReported)
        },
        of(
            .agents, "flow.remote_unknown",
            beside: "remote_address = NULL, remote_port = NULL, destination = NULL, destination_unknown = 2"
        ) { $0.flow.remote = .unknown(.notReported) },
        of(
            .agents, "flow.destination_unknown",
            beside: "destination = NULL, remote_address = NULL, remote_port = NULL, remote_unknown = 2"
        ) { $0.flow.remote = .unknown(.notReported) },
        // Which way it went says that it reached this Mac. Without that it is an address, as it always is then, and
        // nothing says whether that was new.
        of(.thisMac, "flow.direction") {
            $0.flow.direction = .unknown(.notReported)
            $0.firstContact = try FlowFirstContact(forActor: .unknown(.notReported), forMac: .unknown(.notReported))
        },
        of(.agents, "flow.new_for_actor_unknown", beside: "new_for_actor = NULL") {
            $0.firstContact = try FlowFirstContact(forActor: .unknown(.notReported), forMac: .known(true))
        },
        of(.agents, "flow.new_for_mac_unknown", beside: "new_for_mac = NULL") {
            $0.firstContact = try FlowFirstContact(forActor: .known(true), forMac: .unknown(.notReported))
        },
        // What was not kept stays so, whichever of its reasons is lost.
        of(.browsers, "flow.local_unknown"), of(.browsers, "flow.remote_unknown"), of(.browsers, "flow.host_unknown"),
        of(.browsers, "flow.new_for_actor_unknown"), of(.browsers, "flow.new_for_mac_unknown"),
    ]

    private static let ofJoins: [[UnknownFact]] = [
        of(.agents, "flow.strength") { $0.who.strength = .incomplete },
        of(.agents, "flow.join_flags", [32, 99, -1]) { $0.who.strength = .incomplete },
        of(.agents, "flow.tool") { $0.who.tool = .notKnown(.notReported) },
        of(.agents, "flow.tool_unknown", beside: "tool = 2") { $0.who.tool = .notKnown(.notReported) },
        of(.agents, "flow.root_running_unknown", beside: "root_running = NULL") {
            $0.who.rootRunning = .unknown(.notReported)
        },
    ]

    private static let ofProcesses: [[UnknownFact]] = [
        of(.apps, "process.validity") {
            var signing = $0.who.process?.signing.value
            signing?.validity = .notChecked
            $0.who.process = try $0.who.process?.with(signing: signing.map { .known($0) })
        },
        of(
            .apps, "process.signing_unknown",
            beside: "signing_id = NULL, team_id = NULL, platform = NULL, ad_hoc = NULL, validity = NULL"
        ) { $0.who.process = try $0.who.process?.with(signing: .unknown(.notReported)) },
        of(.apps, "process.path_unknown", beside: "path = NULL") {
            $0.who.process = try $0.who.process?.with(path: .unknown(.notReported))
        },
        of(.apps, "process.name_unknown", beside: "name = NULL") {
            $0.who.process = try $0.who.process?.with(name: .unknown(.notReported))
        },
        of(.apps, "process.parent_unknown", beside: "parent_pid = NULL, parent_start = NULL") {
            $0.who.process = try $0.who.process?.with(parent: .unknown(.notReported))
        },
        of(.apps, "process.account") {
            $0.who.process = try $0.who.process?.with(account: .unknown(.notReported))
        },
        of(.apps, "process.account_unknown", beside: "account = NULL") {
            $0.who.process = try $0.who.process?.with(account: .unknown(.notReported))
        },
    ]

    /// Of a program that is not known whole nothing is said, as the writer and the clearing go by none of it.
    private static let ofSessions: [[UnknownFact]] = [
        of(.agents, "session.rule") { $0.who.rootProgram = $0.who.rootProgram.map(Made.ruleNotKnown) },
        of(.agents, "session.root_validity") { $0.who.rootProgram = .notKnown(Made.root()) },
        of(.agents, "session.root_path_unknown", beside: "root_path = NULL") {
            $0.who.rootProgram = .notKnown(Made.root())
        },
        of(.agents, "session.root_signing_unknown", beside: withoutRootSigning) {
            $0.who.rootProgram = .notKnown(Made.root())
        },
    ]

    /// What an actor is follows from its key, and who a session's is from the session. A key that is a path is an app's
    /// or a program's, and is read as a program's. Any other says of nobody who it is. Where the connection went is
    /// told all the same: it is in the store, and no list of browsers can hold what is no path.
    private static let ofActors: [[UnknownFact]] = [
        of(.agents, "actor.kind"), of(.apps, "actor.kind"), of(.macOS, "actor.kind"), of(.agents, "actor.key_kind"),
        of(.apps, "actor.key_kind") {
            let app = $0.who.actor
            $0.who.actor = try FlowActor(
                key: ActorKey(kind: .programPath, payload: app.key.payload, isTruncated: false), kind: .program,
                fallbackName: app.fallbackName
            )
        },
        of(.macOS, "actor.key_kind") {
            $0.who.actor = FlowActor(of: .notKnown(.notReported), sessionKind: nil)
            $0.who.strength = .none
            $0.who.tool = .notKnown(.notReported)
        },
    ]
}
