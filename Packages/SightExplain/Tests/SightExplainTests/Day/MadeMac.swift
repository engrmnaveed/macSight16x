// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// The processes of a Mac as the sampling provider reports them, and the session engine that reads them. One program
/// is an agent's.
///
/// Moments are given in seconds after `Clock.start`, by the Mac's clock. The engine's stream may be some seconds
/// behind.
struct MadeMac {
    static let agentPath = "/opt/example/bin/example-agent"
    static let terminalPath = "/Applications/Example Terminal.app"
    /// The accounts of the person and of somebody else on this Mac.
    static let person: UInt32 = 501
    static let another: UInt32 = 502

    /// When the Mac started, in microseconds.
    private static let boot: Int64 = 1_796_000_000_000_000

    /// The signature of every program here. The agent's is told from another's by its path (`OneAgent`).
    private static let signature = SigningIdentity(
        signingIdentifier: ObservedString("com.example.program"),
        teamIdentifier: ObservedString("EXAMPLETM1"),
        isPlatformBinary: false,
        isAdHoc: false,
        validity: .anchoredToApple
    )

    /// The registry's entry of the agent.
    let entry: RegistryEntry
    /// Whether the look that finds a process has its signature. One is read a look or more later (`sign(_:at:)`).
    var readsSignatures = true
    private let offset: Double
    private var seam: SessionSeam<OneAgent>
    private var running: [ProcessKey: ObservedProcess] = [:]

    init(offset: Double = 0) throws {
        entry = try BundledRegistry.entry(named: "Codex")
        self.offset = offset
        seam = try SessionSeam(engine: SessionEngine(
            recognizer: OneAgent(
                agent: entry.key,
                identity: RegistryIdentity(
                    sequence: 1, digest: #require(RegistryDigest(bytes: Array(repeating: 1, count: 32)))
                )
            ),
            began: Date(timeIntervalSince1970: Double(Self.boot) / 1_000_000 - 1),
            home: #require(ProjectRule(home: "/Users/example")),
            startsAreExact: false
        ))
    }

    /// What the engine says now, once the moment is over.
    var snapshot: SessionSnapshot {
        var seam = seam
        seam.settle()
        return seam.snapshot()
    }

    /// A process by its number, and by how many seconds after the Mac it started.
    func key(_ pid: Int32, started: Int64 = 0) -> ProcessKey {
        ProcessKey(pid: pid, startMicroseconds: Self.boot + started * 1_000_000 + Int64(pid))
    }

    /// The session of the agent that runs as a process.
    func root(_ process: ProcessKey) -> SessionRoot {
        SessionRoot(process: process, agent: entry.key, rule: .codeSignature)
    }

    /// A look finds a process.
    @discardableResult
    mutating func start(
        _ process: ProcessKey,
        _ path: String = "/usr/bin/example",
        of parent: ProcessKey? = nil,
        owner: UInt32 = person,
        at time: Double
    ) -> ProcessKey {
        let moment = Clock.at(time - offset)
        let record = ObservedProcess(
            key: process,
            source: .sampling,
            parent: .known(parent ?? ProcessKey(pid: 1, startMicroseconds: Self.boot)),
            ownerUserID: .known(owner),
            executablePath: .known(ObservedString(path)),
            name: .unknown(.notReported),
            signing: readsSignatures ? .known(Self.signature) : .unknown(.notReported),
            // Only that of the person's own processes can be read.
            workingDirectory: owner == Self.person
                ? .known(ObservedString("/opt/work/acme-api")) : .unknown(.notCovered),
            responsible: .unknown(.notCovered),
            firstSeen: moment,
            lastSeen: moment,
            exit: nil
        )
        running[process] = record
        seam.apply(.appeared(record))
        return process
    }

    /// A look has the signature of a process that was found before.
    mutating func sign(_ process: ProcessKey, at time: Double) {
        guard var record = running[process] else { return }
        record.signing = .known(Self.signature)
        record.lastSeen = Clock.at(time - offset)
        running[process] = record
        seam.apply(.changed(record))
    }

    /// A look does not find a process any more.
    mutating func exit(_ process: ProcessKey, at time: Double) {
        guard var record = running.removeValue(forKey: process) else { return }
        record.exit = ProcessExit(time: Clock.at(time - offset), isExact: false)
        seam.apply(.exited(record))
    }

    /// The first look is over: every process was told of.
    mutating func open() {
        seam.apply(.resynchronized)
        seam.settle()
    }

    /// Every process that ran before the first look has been asked for its signature, by a look at some time.
    mutating func endFirstPass(at time: Double) {
        seam.apply(.firstPassEnded(Clock.at(time - offset)))
        seam.settle()
    }

    /// No look was made for some time.
    mutating func gap(_ from: Double, _ to: Double) throws {
        try seam.apply(.gap(#require(ObservationGap(
            from: Clock.at(from - offset), to: Clock.at(to - offset), reason: .notRunning
        ))))
    }

    /// Something that is no agent's starts and exits, once an hour.
    mutating func pass(hours: ClosedRange<Int>) {
        for hour in hours {
            let process = start(key(Int32(1000 + hour)), at: Double(hour * 3600))
            exit(process, at: Double(hour * 3600) + 5)
        }
    }
}

extension DayTelling {
    /// The sessions going on, for the person whose Mac it is, or for another.
    func sessionsGoingOn(in snapshot: SessionSnapshot?, personUserID: UInt32 = MadeMac.person) -> SessionsGoingOn {
        sessions.goingOn(in: snapshot, personUserID: personUserID)
    }
}

/// Recognizes the agent by where its program is, once the signature was read, as every rule of the registry asks.
struct OneAgent: SessionAgentRecognizer {
    let agent: AgentKey
    let identity: RegistryIdentity

    var fullIdentity: RecognizerIdentity {
        RecognizerIdentity(registry: identity)
    }

    func facts(of _: AgentKey) -> SessionAgentFacts? {
        SessionAgentFacts(kind: .agent, surface: .cli, defaultScope: nil)
    }

    func sessionRoot(_ process: ObservedProcess) -> AgentMatch? {
        guard process.signing.isKnown, case let .known(path) = process.executablePath,
              path.untrusted == MadeMac.agentPath else { return nil }
        return AgentMatch(agent: agent, rule: .codeSignature)
    }
}
