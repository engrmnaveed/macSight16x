// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightActorsSessions
import SightCore
@testable import SightFlows
import SightNet

/// Made-up values for the tests. Addresses are from the documentation ranges (192.0.2.0/24, 198.51.100.0/24,
/// 203.0.113.0/24, 2001:db8::/32), loopback and the unspecified addresses; programs, paths and keys are invented.
enum Fixture {
    /// A store time, `seconds` after a fixed moment.
    static func time(_ seconds: Double) -> Date {
        Date(timeIntervalSince1970: 1_800_000_000 + seconds)
    }

    /// A connection's identifier, numbered.
    static func connectionID(_ number: UInt8) -> ConnectionID {
        ConnectionID(rawValue: UUID(uuid: (0, 0, 0, 0, 0, 0, 0x40, 0, 0x80, 0, 0, 0, 0, 0, 0, number)))
    }

    static func endpoint(_ address: InternetAddress, _ port: UInt16) -> Endpoint {
        Endpoint(address: address, port: port)
    }

    static let documentation4 = InternetAddress.ipv4(203, 0, 113, 7)
    static let documentation6 = InternetAddress.ipv6(high: 0x2001_0DB8_0000_0000, low: 1)
    static let local = Endpoint(address: .ipv4(192, 0, 2, 10), port: 51000)

    static let processKey = ProcessKey(pid: 4242, startMicroseconds: 1_799_999_000_000_000)
    static let rootKey = ProcessKey(pid: 4000, startMicroseconds: 1_799_998_000_000_000)
    static let agentKey = AgentKey(rawValue: "example-agent")
    static let root = SessionRoot(process: rootKey, agent: agentKey, rule: .codeSignature)
    /// The program that session was recognized by, which is on no list of browsers.
    static let rootProgram = FlowRootProgram(MadeSession.agentProgram, of: root)
    /// One agent key in two Unicode forms, which Swift's text calls equal and whose bytes differ.
    static let composedRoot = SessionRoot(
        process: rootKey,
        agent: AgentKey(rawValue: "\u{E9}xample"),
        rule: .codeSignature
    )
    static let decomposedRoot = SessionRoot(
        process: rootKey,
        agent: AgentKey(rawValue: "e\u{301}xample"),
        rule: .codeSignature
    )
    static let appPath = ObservedString("/Applications/Example Editor.app")
    static let programPath = ObservedString("/opt/example/bin/example-tool")

    /// A connection's facts, open, with the fields a test does not name filled in.
    static func facts(
        remote: FlowFact<Endpoint> = .known(endpoint(documentation4, 443)),
        local: FlowFact<Endpoint> = .known(Fixture.local),
        direction: FlowFact<Direction> = .known(.outbound),
        hostName: FlowFact<ObservedHostName> = .unknown(.notCovered),
        bytes: FlowFact<ByteCounts> = .unknown(.notCovered),
        process: FlowFact<ProcessKey> = .known(processKey),
        firstSeen: Date = time(0),
        lastSeen: Date = time(5),
        end: FlowEnd? = nil,
        sighted: Bool? = true
    ) throws(FlowValueRefusal) -> FlowFacts {
        try FlowFacts(
            connection: connectionID(1),
            source: .sampling,
            process: process,
            transport: .known(.tcp),
            local: local,
            remote: remote,
            direction: direction,
            hostName: hostName,
            bytes: bytes,
            firstSeen: firstSeen,
            firstSeenIsStart: false,
            lastSeen: lastSeen,
            end: end,
            sighted: sighted
        )
    }

    /// A process's facts, as the store keeps them, for `key`.
    static func process(
        _ key: ProcessKey = processKey,
        name: FlowFact<ObservedString> = .known(ObservedString("example-tool"))
    ) -> FlowProcess {
        try! FlowProcess(
            key: key,
            path: .known(programPath),
            name: name,
            signing: .unknown(.notReported),
            parent: .known(rootKey),
            account: .known(.person)
        )
    }

    /// The attribution of a program, observed, made by the program itself.
    static func programAttribution(process: FlowProcess? = Fixture.process()) throws(FlowValueRefusal)
        -> FlowAttribution
    {
        try FlowAttribution(
            process: process,
            actor: FlowActor(of: .program(path: programPath), sessionKind: nil),
            rootProgram: nil,
            strength: .observed,
            chainComplete: nil,
            rootRunning: nil,
            joinFlags: [],
            tool: .subjectItself
        )
    }

    /// The attribution of an agent's session, observed, made through a tool the session ran.
    static func sessionAttribution(process: FlowProcess? = Fixture.process()) throws(FlowValueRefusal)
        -> FlowAttribution
    {
        try FlowAttribution(
            process: process,
            actor: FlowActor(of: .session(root), sessionKind: .agent),
            rootProgram: rootProgram,
            strength: .observed,
            chainComplete: true,
            rootRunning: .known(true),
            joinFlags: [],
            tool: .namedByProcess
        )
    }

    /// A session of the example agent, going on, with the fields a test does not name filled in.
    static func session(
        root: SessionRoot = Fixture.root,
        actor: FlowActor? = nil,
        outer: SessionRoot? = nil,
        project: FlowSessionFact<FlowProject> = .absent,
        hostName: FlowSessionFact<ObservedString> = .absent,
        firstSeen: Date = time(0),
        end: FlowSessionEnd? = nil
    ) throws(FlowValueRefusal) -> FlowSession {
        try FlowSession(
            rootProgram: .notKnown(root),
            actor: actor ?? FlowActor(of: .session(root), sessionKind: .agent),
            outer: outer,
            isChainComplete: true,
            project: project,
            hostName: hostName,
            firstSeen: firstSeen,
            firstSeenIsStart: false,
            end: end
        )
    }

    /// A first contact that was not worked out because the far end was not kept.
    static let notKeptContact = try! FlowFirstContact(forActor: .unknown(.notKept), forMac: .unknown(.notKept))

    /// Whether `body` throws exactly `refusal`.
    static func refuses(
        _ refusal: FlowValueRefusal,
        _ body: () throws(FlowValueRefusal) -> some Any
    ) -> Bool {
        do {
            _ = try body()
            return false
        } catch {
            return error == refusal
        }
    }
}
