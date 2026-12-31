// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightActorsSessions
import SightCore
@testable import SightFlows
import SightNet
@testable import SightStore
import Testing

/// Made-up values for the store's tests: documentation addresses, invented programs and keys.
enum Made {
    /// A valid list that names none of the programs in the fixture.
    static let unrelated = BrowserList(bundlePaths: [ObservedString("/Applications/Unmet.app")], signatures: [])

    /// A store time, some seconds after a whole hour.
    static func time(_ seconds: Double) -> Date {
        Date(timeIntervalSince1970: FlowRows.start + seconds)
    }

    /// The whole hour itself, in Unix seconds.
    static let minute = Int64(FlowRows.minute)

    static func address(_ last: UInt8, port: UInt16 = 443) -> Endpoint {
        Endpoint(address: .ipv4(203, 0, 113, last), port: port)
    }

    /// The key of the destination at `address(last)`.
    static func destination(_ last: UInt8) throws -> DestinationKey {
        try DestinationKey(bytes: [0x01, 203, 0, 113, last])
    }

    static func processKey(_ pid: Int32) -> ProcessKey {
        ProcessKey(pid: pid, startMicroseconds: 1_796_342_000_000_000)
    }

    /// A process whose every fact is known.
    static func process(_ pid: Int32, name: String = "example-tool") throws -> FlowProcess {
        try FlowProcess(
            key: processKey(pid),
            path: .known(ObservedString("/opt/example/bin/example-tool")),
            name: .known(ObservedString(name)),
            signing: .known(SigningIdentity(
                signingIdentifier: ObservedString("com.example.tool"),
                teamIdentifier: ObservedString("EXAMPLETEAM"),
                isPlatformBinary: false,
                isAdHoc: false,
                validity: .validWithoutAppleAnchor
            )),
            parent: .known(processKey(4000)),
            account: .known(.person)
        )
    }

    /// A process nothing is known of but its key.
    static func bareProcess(_ pid: Int32, reason: UnknownCode = .notReported) throws -> FlowProcess {
        try FlowProcess(
            key: processKey(pid),
            path: .unknown(reason),
            name: .unknown(reason),
            signing: .unknown(reason),
            parent: .unknown(reason),
            account: .unknown(reason)
        )
    }

    static func root(_ pid: Int32 = 4000, agent: String = "example-agent") -> SessionRoot {
        SessionRoot(process: processKey(pid), agent: AgentKey(rawValue: agent), rule: .codeSignature)
    }

    static let rootPath = "/opt/example/bin/example-agent"

    /// Who signed the program of the made-up agents: nobody any list of the tests names.
    static let rootSigning = signing("com.example.agent")

    static func signing(
        _ identifier: String,
        team: String? = "EXAMPLETEAM",
        validity: SignatureValidity = .anchoredToApple
    ) -> SigningIdentity {
        SigningIdentity(
            signingIdentifier: ObservedString(identifier),
            teamIdentifier: team.map { ObservedString($0) },
            isPlatformBinary: false,
            isAdHoc: false,
            validity: validity
        )
    }

    /// The program a session was recognized by, every fact of it known unless a test says otherwise.
    static func program(
        of session: SessionRoot = root(),
        path: FlowFact<ObservedString> = .known(ObservedString(rootPath)),
        signing: FlowFact<SigningIdentity> = .known(rootSigning)
    ) -> FlowRootProgram {
        FlowRootProgram(session: session, path: path, signing: signing)
    }

    /// The attribution of an app, observed.
    static func app(
        _ path: String = "/Applications/Example.app",
        process: FlowProcess?,
        joinFlags: JoinFlags = []
    ) throws -> FlowAttribution {
        try attribution(of: .app(bundlePath: ObservedString(path)), process: process, joinFlags: joinFlags)
    }

    /// The key of the app at a path.
    static func appKey(_ path: String = "/Applications/Example.app") -> ActorKey {
        ActorKey(of: .app(bundlePath: ObservedString(path)))
    }

    /// The list of browsers that holds the apps and programs with some keys, and what lies inside them.
    static func list(_ browsers: Set<ActorKey>) -> BrowserList {
        BrowserList(
            bundlePaths: browsers.compactMap { String(bytes: $0.payload, encoding: .utf8).map { ObservedString($0) } },
            signatures: []
        )
    }

    /// The attribution of any actor that is not a session.
    static func attribution(
        of actor: AttributedActor,
        process: FlowProcess?,
        joinFlags: JoinFlags = []
    ) throws -> FlowAttribution {
        let actor = FlowActor(of: actor, sessionKind: nil)
        return try FlowAttribution(
            process: process,
            actor: actor,
            rootProgram: nil,
            strength: actor.key.kind == .notKnown ? .none : .observed,
            chainComplete: nil,
            rootRunning: nil,
            joinFlags: joinFlags,
            tool: .subjectItself
        )
    }

    /// The attribution of an agent's session, observed, made by a tool the session ran.
    static func agent(
        _ root: SessionRoot = root(),
        program: FlowRootProgram? = nil,
        process: FlowProcess?,
        kind: SessionKind = .agent,
        registryName: ObservedString? = nil,
        joinFlags: JoinFlags = []
    ) throws -> FlowAttribution {
        try FlowAttribution(
            process: process,
            actor: FlowActor(of: .session(root), sessionKind: kind, registryName: registryName),
            rootProgram: program ?? self.program(of: root),
            strength: .observed,
            chainComplete: true,
            rootRunning: .known(true),
            joinFlags: joinFlags,
            tool: process?.name.isKnown == true ? .namedByProcess : .subjectItself
        )
    }
}

/// A session to write, with right values that a test changes one at a time.
struct MadeSession {
    var root = Made.root()
    /// The program it was recognized by; one of which everything is known unless a test says otherwise.
    var program: FlowRootProgram?
    var kind = SessionKind.agent
    var registryName: ObservedString?
    var outer: SessionRoot?
    var isChainComplete = true
    var project: FlowSessionFact<FlowProject> = .absent
    var hostName: FlowSessionFact<ObservedString> = .absent
    var firstSeen = 0.0
    var firstSeenIsStart = false
    var end: (lastSeen: Double, foundGone: Double)?

    func session() throws -> FlowSession {
        try FlowSession(
            rootProgram: program ?? Made.program(of: root),
            actor: FlowActor(of: .session(root), sessionKind: kind, registryName: registryName),
            outer: outer,
            isChainComplete: isChainComplete,
            project: project,
            hostName: hostName,
            firstSeen: Made.time(firstSeen),
            firstSeenIsStart: firstSeenIsStart,
            end: end.map {
                try FlowSessionEnd(
                    lastSeen: Made.time($0.lastSeen),
                    foundGone: Made.time($0.foundGone),
                    isExact: false
                )
            }
        )
    }
}

/// A connection to write, with right values that a test changes one at a time. As first made, it is one the sampling
/// provider saw, of an app; `exact()` is one a provider with exact times was told of.
struct MadeFlow {
    var number: UInt8 = 1
    /// An identifier of its own, for a test with more connections than numbers.
    var identifier: ConnectionID?
    var source = ConnectionProviderID.sampling
    var attribution: FlowAttribution
    var remote: FlowFact<Endpoint> = .known(Made.address(7))
    var local: FlowFact<Endpoint> = .known(Endpoint(address: .ipv4(192, 0, 2, 10), port: 50000))
    var direction: FlowFact<Direction> = .known(.outbound)
    var hostName: FlowFact<ObservedHostName> = .unknown(.notCovered)
    var bytes: FlowFact<ByteCounts> = .unknown(.notCovered)
    var process: FlowFact<ProcessKey>?
    var transport: FlowFact<Transport> = .known(.tcp)
    var firstSeen = 5.0
    var firstSeenIsStart = false
    var lastSeen = 5.0
    var end: FlowEnd?
    var sighted: Bool? = true

    init(_ number: UInt8 = 1, _ attribution: FlowAttribution? = nil) throws {
        self.number = number
        self.attribution = try attribution ?? Made.app(process: Made.process(4242))
    }

    /// The same, seen from a second on.
    static func seen(
        _ number: UInt8,
        at second: Double,
        to remote: UInt8 = 7,
        _ attribution: FlowAttribution? = nil
    ) throws -> MadeFlow {
        var flow = try MadeFlow(number, attribution)
        flow.remote = .known(Made.address(remote))
        flow.firstSeen = second
        flow.lastSeen = second
        return flow
    }

    static func exact(_ number: UInt8 = 1, _ attribution: FlowAttribution? = nil) throws -> MadeFlow {
        var flow = try MadeFlow(number, attribution)
        flow.source = .contentFilter
        flow.hostName = .known(ObservedHostName(name: ObservedString("www.example.com"), source: .flow))
        flow.bytes = .known(ByteCounts(sent: 100, received: 2000))
        flow.firstSeenIsStart = true
        flow.sighted = nil
        return flow
    }

    var id: ConnectionID {
        identifier ?? ConnectionID(rawValue: UUID(uuid: (0, 0, 0, 0, 0, 0, 0x40, 0, 0x80, 0, 0, 0, 0, 0, 0, number)))
    }

    func facts() throws -> FlowFacts {
        try FlowFacts(
            connection: id,
            source: source,
            process: process ?? attribution.process.map { .known($0.key) } ?? .unknown(.notReported),
            transport: transport,
            local: local,
            remote: remote,
            direction: direction,
            hostName: hostName,
            bytes: bytes,
            firstSeen: Made.time(firstSeen),
            firstSeenIsStart: firstSeenIsStart,
            lastSeen: Made.time(lastSeen),
            end: end,
            sighted: sighted
        )
    }

    /// The change that opens it, its far end left out where Sight does not keep it.
    func opened(_ run: FlowRunID, farEndNotKept: Bool = false) throws -> FlowChange {
        let facts = try farEndNotKept ? facts().farEndNotKept() : facts()
        return try .opened(FlowOpening(
            run: run,
            facts: facts,
            attribution: attribution,
            destination: facts.destination
        ))
    }

    func updated(farEndNotKept: Bool = false) throws -> FlowChange {
        try .updated(farEndNotKept ? facts().farEndNotKept() : facts())
    }

    func revised(_ attribution: FlowAttribution, keepsFarEnd: Bool = true) throws -> FlowChange {
        try .revised(FlowRevision(connection: id, attribution: attribution, keepsFarEnd: keepsFarEnd))
    }

    func endedInsideGap(
        from: Double,
        to: Double,
        reason: GapReason = .notRunning,
        bytes: UnknownCode = .notCovered,
        lastSeen: Double? = nil
    ) throws -> FlowChange {
        let gap = ObservationGap(from: Made.time(from), to: Made.time(to), reason: reason)
        return try .endedInsideGap(FlowEndInsideGap(
            connection: id,
            gap: #require(gap),
            bytes: bytes,
            lastSeen: lastSeen.map(Made.time)
        ))
    }
}
