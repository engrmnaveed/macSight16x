// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore

// Fixtures for the session engine. Every program, path, team, signing identifier, account and folder here is made
// up; nothing was observed on a real machine, and no agent here is a real product.

/// A made-up registry file, read and matched by the real reader and matcher.
enum EngineRegistry {
    static let agent = AgentKey(rawValue: "example-agent")
    static let otherAgent = AgentKey(rawValue: "other-agent")
    static let pathAgent = AgentKey(rawValue: "path-agent")
    static let bot = AgentKey(rawValue: "example-bot")

    /// The file of this sequence. Without `agent` or `other`, it does not know the agent or the other one; with
    /// `agentPath`, the agent has a path rule beside its signature rule; `otherKey` is the other agent's key, and
    /// `adding` one more entry, as its JSON.
    static func matcher(
        sequence: Int = 1,
        agent: Bool = true,
        other: Bool = true,
        otherKey: AgentKey = otherAgent,
        agentPath: Bool = false,
        adding added: String? = nil
    ) -> AgentMatcher {
        let agentPathRule = #",{"kind":"executablePath","directory":"/opt/example/bin","name":"example-agent"}"#
        let entries = [
            agent ? entry(
                "example-agent", "Example Agent", "agent", "cli",
                sig("EXAMPLETM1", "com.example.agent") + (agentPath ? agentPathRule : "")
            ) : nil,
            other ? entry(
                otherKey.rawValue, "Other Agent", "agent", "desktop", sig("EXAMPLETM2", "com.example.other")
            ) : nil,
            entry(
                "path-agent",
                "Path Agent",
                "agent",
                "cli",
                #"{"kind":"executablePath","# +
                    #""directory":"/opt/example/tools","name":"path-agent"}"#
            ),
            entry("example-bot", "Example Bot", "bot", "service", sig("EXAMPLETM3", "com.example.bot")),
            added,
        ].compactMap(\.self).joined(separator: ",")
        let bytes = AgentsFile.file(sequence: sequence, agents: entries)
        let registry = try! AgentRegistry(decoding: bytes)
        return AgentMatcher(registry, digest: RegistryDigest.sha256(of: bytes)!)
    }

    private static func sig(_ team: String, _ id: String) -> String {
        #"{"kind":"codeSignature","teamId":"\#(team)","signingId":"\#(id)"}"#
    }

    private static func entry(
        _ key: String,
        _ name: String,
        _ kind: String,
        _ surface: String,
        _ rule: String
    ) -> String {
        #"{"key":"\#(key)","name":"\#(name)","vendor":"Example Vendor","kind":"\#(kind)","surface":"\#(surface)","# +
            #""sessionRoot":true,"match":[\#(rule)],"modelHosts":[],"defaultScope":"coding-agent"}"#
    }
}

/// A made-up program: where it lives and who signed it.
struct EngineProgram: Hashable {
    var path: Observed<ObservedString>
    var signing: Observed<SigningIdentity>

    static func signed(_ path: String, _ id: String, team: String) -> EngineProgram {
        let signing = SigningIdentity(
            signingIdentifier: ObservedString(id),
            teamIdentifier: ObservedString(team),
            isPlatformBinary: false,
            isAdHoc: false,
            validity: .anchoredToApple
        )
        return EngineProgram(path: .known(ObservedString(path)), signing: .known(signing))
    }

    static func platform(_ path: String) -> EngineProgram {
        let signing = SigningIdentity(
            signingIdentifier: ObservedString("com.example.platform"),
            teamIdentifier: nil,
            isPlatformBinary: true,
            isAdHoc: false,
            validity: .anchoredToApple
        )
        return EngineProgram(path: .known(ObservedString(path)), signing: .known(signing))
    }

    static let agent = signed("/opt/example/bin/example-agent", "com.example.agent", team: "EXAMPLETM1")
    static let otherAgent = signed("/opt/example/bin/other-agent", "com.example.other", team: "EXAMPLETM2")
    static let bot = signed("/opt/example/bin/example-bot", "com.example.bot", team: "EXAMPLETM3")
    /// A file placed at the path agent's rule, signed ad hoc: anything there is that agent.
    static let pathAgent = EngineProgram(
        path: .known(ObservedString("/opt/example/tools/path-agent")),
        signing: .known(SigningIdentity(
            signingIdentifier: ObservedString("path-agent"),
            teamIdentifier: nil,
            isPlatformBinary: false,
            isAdHoc: true,
            validity: .validWithoutAppleAnchor
        ))
    )
    static let shell = platform("/bin/zsh")
    static let curl = platform("/usr/bin/curl")
    static let node = signed("/opt/example/bin/node", "com.example.node", team: "EXAMPLETM4")
    static let tmux = signed("/opt/example/bin/tmux", "com.example.tmux", team: "EXAMPLETM4")
    static let terminal = signed(
        "/Applications/Example Terminal.app/Contents/MacOS/Example Terminal", "com.example.terminal", team: "EXAMPLETM5"
    )
    static let unreadable = EngineProgram(path: .unknown(.notReported), signing: .unknown(.notReported))

    /// The program at the agent's path, signed by another team.
    static let atTheAgentsPath = signed("/opt/example/bin/example-agent", "com.example.copy", team: "EXAMPLETM6")

    /// The program as a provider reports it before it has read its signature.
    var unread: EngineProgram {
        EngineProgram(path: path, signing: .unknown(.notReported))
    }
}

/// A process world written as a stream, one event at a time, on a stream clock that the test moves.
struct EngineWorld {
    static let base = Date(timeIntervalSince1970: 1_800_000_000)
    static let boot: Int64 = 1_795_000_000_000_000
    static let launchd = ProcessKey(pid: 1, startMicroseconds: boot)
    /// Before every process a world starts, so that no session reads as possibly incomplete for that reason.
    static let began = Date(timeIntervalSince1970: Double(boot) / 1_000_000 - 1)

    var events: [ProcessEvent] = []
    var records: [ProcessKey: ObservedProcess] = [:]
    var now: TimeInterval = 0
    var started: Int64 = 1000
    var isExact = true

    var time: Date {
        Self.base.addingTimeInterval(now)
    }

    mutating func tick(_ seconds: TimeInterval = 1) {
        now += seconds
    }

    /// Starts a process. `parent` nil means `launchd`; `startedAt` overrides its start, in microseconds after boot.
    @discardableResult
    mutating func start(
        _ pid: Int32,
        _ program: EngineProgram,
        parent: ProcessKey? = nil,
        cwd: String? = "/Users/example/dev/acme-api",
        startedAt: Int64? = nil,
        unknownParent: Bool = false,
        responsible: ProcessKey? = nil,
        owner: Observed<UInt32> = .known(501)
    ) -> ProcessKey {
        started += 1000
        let key = ProcessKey(pid: pid, startMicroseconds: Self.boot + (startedAt ?? started))
        let record = ObservedProcess(
            key: key,
            source: .demo,
            parent: unknownParent ? .unknown(.notReported) : .known(parent ?? Self.launchd),
            ownerUserID: owner,
            executablePath: program.path,
            name: .unknown(.notReported),
            signing: program.signing,
            workingDirectory: cwd.map { .known(ObservedString($0)) } ?? .unknown(.notReported),
            responsible: responsible.map { .known($0) } ?? .unknown(.notReported),
            firstSeen: time,
            lastSeen: time,
            exit: nil
        )
        records[key] = record
        events.append(.appeared(record))
        return key
    }

    /// Replaces a process's program, and its working directory if one is given.
    mutating func exec(_ key: ProcessKey, _ program: EngineProgram, cwd: String? = nil) {
        guard var record = records[key] else { return }
        record.executablePath = program.path
        record.signing = program.signing
        if let cwd {
            record.workingDirectory = .known(ObservedString(cwd))
        }
        record.lastSeen = time
        records[key] = record
        events.append(.changed(record))
    }

    /// Changes a process's working directory.
    mutating func chdir(_ key: ProcessKey, _ cwd: String) {
        guard var record = records[key] else { return }
        record.workingDirectory = .known(ObservedString(cwd))
        record.lastSeen = time
        records[key] = record
        events.append(.changed(record))
    }

    /// Changes the account a process runs as, and its program if one is given.
    mutating func runAs(_ key: ProcessKey, _ owner: Observed<UInt32>, _ program: EngineProgram? = nil) {
        guard var record = records[key] else { return }
        record.ownerUserID = owner
        if let program {
            record.executablePath = program.path
            record.signing = program.signing
        }
        record.lastSeen = time
        records[key] = record
        events.append(.changed(record))
    }

    mutating func exit(_ key: ProcessKey) {
        guard var record = records[key] else { return }
        record.exit = ProcessExit(time: time, isExact: isExact)
        if isExact {
            record.lastSeen = time
        }
        records[key] = record
        events.append(.exited(record))
    }
}

/// Identifiers counted up from one, so that two runs of a stream give equal sessions.
struct CountingProjectIDs: ProjectIDSource {
    var count: UInt64 = 0

    mutating func next() -> ProjectID {
        count += 1
        return ProjectID(rawValue: UUID(uuidString: String(format: "00000000-0000-0000-0000-%012llx", count))!)
    }
}

typealias Engine = SessionEngine<AgentMatcher>

extension Engine {
    /// An engine over the fixture registry for the made-up account, with its opening already ended.
    static func fixture(
        registry: AgentMatcher = EngineRegistry.matcher(),
        began: Date = EngineWorld.began,
        limits: SessionEngineLimits = SessionEngineLimits(),
        startsAreExact: Bool = true,
        opened: Bool = true
    ) -> Engine {
        var engine = Engine(
            recognizer: registry,
            began: began,
            home: ProjectFixture.rule,
            startsAreExact: startsAreExact,
            projectIDs: CountingProjectIDs(),
            limits: limits
        )
        if opened {
            engine.apply(.resynchronized)
        }
        return engine
    }
}

extension SessionEngine {
    /// Applies every event of a world it has not applied yet, from `from`, and settles.
    mutating func run(_ world: EngineWorld, from start: inout Int) {
        for event in world.events[start...] {
            apply(event)
        }
        start = world.events.count
        settle()
    }

    /// Every process with an answer, and whether an answer of no session may have lost one.
    var doubts: [ProcessKey: Bool] {
        tracked.mapValues(\.mayHaveLostSession)
    }

    /// The session of this root, which the test expects the engine to keep.
    func session(_ process: ProcessKey, _ agent: AgentKey = EngineRegistry.agent, rule: MatchRule = .codeSignature)
        -> AgentSession?
    {
        sessions[SessionRoot(process: process, agent: agent, rule: rule)]
    }
}

/// A root of the fixture registry's agents.
func engineRoot(_ process: ProcessKey, _ agent: AgentKey = EngineRegistry.agent, rule: MatchRule = .codeSignature)
    -> SessionRoot
{
    SessionRoot(process: process, agent: agent, rule: rule)
}
