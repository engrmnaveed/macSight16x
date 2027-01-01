// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
@testable import SightFlows
import Synchronization
import Testing

/// A process provider the test speaks for, under a real session service. It can be held on what the service asks of it.
final class ServiceProcesses: ProcessProvider {
    /// The streams it gave, and one that the next to subscribe is given: what is sent before that waits on it.
    private let streams = Mutex<(given: Int, all: [ReadStream<ProcessEvent>])>((0, [ReadStream()]))
    /// Whether the next to ask for a watch is held, and who is.
    private let held = Mutex<(isHeld: Bool, waiting: [CheckedContinuation<Void, Never>])>((false, []))

    /// Whether the service waits for it to come back.
    var isHolding: Bool {
        held.withLock { !$0.waiting.isEmpty }
    }

    func capabilities() async -> ProcessCapabilities {
        .sampling
    }

    /// How often it was subscribed to.
    var subscriptions: Int {
        streams.withLock(\.given)
    }

    func events() -> AsyncStream<ProcessEvent> {
        streams.withLock { streams in
            if streams.given == streams.all.count {
                streams.all.append(ReadStream())
            }
            defer { streams.given += 1 }
            return streams.all[streams.given]
        }.reading()
    }

    func setProcessAttention(_ attention: Attention) async {
        guard attention.isWatched else { return }
        await withCheckedContinuation { continuation in
            let isHeld = held.withLock { held in
                guard held.isHeld else { return false }
                held.waiting.append(continuation)
                return true
            }
            if !isHeld {
                continuation.resume()
            }
        }
    }

    /// Being asked to watch does not come back until `release()`.
    func hold() {
        held.withLock { $0.isHeld = true }
    }

    func release() {
        let waiting = held.withLock { held in
            defer { held = (false, []) }
            return held.waiting
        }
        waiting.forEach { $0.resume() }
    }

    /// Sends events on the latest stream.
    func send(_ events: [ProcessEvent]) {
        let latest = streams.withLock { $0.all[$0.all.count - 1] }
        events.forEach { latest.send($0) }
    }
}

/// The processes of a Mac on which an agent is busy: a shell with an agent under it that runs tools, each under the
/// one before in lines of ten, and tools that the shell runs itself. Everything about them is made up.
struct ServiceLines {
    static let lineLength = 10

    private(set) var records: [ObservedProcess] = []
    let shell: ProcessKey
    let agent: ProcessKey
    /// The tools of the agent's session.
    private(set) var inside: [ProcessKey] = []
    /// The tools that no agent runs.
    private(set) var outside: [ProcessKey] = []

    /// The program that the agent runs.
    let program: SeamProgram
    /// The agent's record once its signature has been read.
    let signedAgent: ObservedProcess

    /// With `isAgentSigned` false, the agent's signature has not been read at the opening, so nothing says yet that it
    /// is one.
    init(
        inside insideCount: Int,
        outside outsideCount: Int,
        of program: SeamProgram = .signedAgent,
        isAgentSigned: Bool = true
    ) {
        self.program = program
        shell = Self.key(500)
        agent = Self.key(600)
        signedAgent = Self.record(agent, program, under: shell)
        add(shell, .shell, under: SeamProcess.launchd)
        records.append(signedAgent)
        if !isAgentSigned {
            records[1].signing = .unknown(.notReported)
        }
        var parent = agent
        for index in 0 ..< insideCount {
            let tool = Self.key(1000 + index)
            add(tool, .tool, under: index.isMultiple(of: Self.lineLength) ? agent : parent)
            inside.append(tool)
            parent = tool
        }
        for index in 0 ..< outsideCount {
            let tool = Self.key(10000 + index)
            add(tool, .tool, under: shell)
            outside.append(tool)
        }
    }

    var session: SessionRoot? {
        program.agentKey.map { SessionRoot(process: agent, agent: $0, rule: .codeSignature) }
    }

    /// One more tool, by a number of its own, which starts after the opening and is first seen at a moment.
    func tool(_ number: Int, under parent: ProcessKey, at seconds: Double) -> ObservedProcess {
        var tool = Self.record(Self.key(20000 + number), .tool, under: parent)
        tool.firstSeen = CoreBench.streamTime(seconds)
        tool.lastSeen = tool.firstSeen
        return tool
    }

    /// The provider's opening: every process, a parent before its children, and the marker.
    var opening: [ProcessEvent] {
        records.map(ProcessEvent.appeared) + [.resynchronized]
    }

    /// A real session service that has read the opening, and the provider under it.
    func service(recognizer: ToldRecognizer? = nil) async throws
        -> (service: SessionService<ToldRecognizer>, provider: ServiceProcesses)
    {
        let provider = ServiceProcesses()
        let service = try await SessionService.start(
            provider: provider,
            recognizer: recognizer ?? SeamKnowledge().recognizer(),
            began: CoreBench.streamTime(-1000),
            home: #require(ProjectRule(home: "/Users/example"))
        )
        provider.send(opening)
        await service.waitUntilTaken(opening.count)
        return (service, provider)
    }

    private static func key(_ pid: Int) -> ProcessKey {
        ProcessKey(pid: Int32(pid), startMicroseconds: 1_799_990_000_000_000 + Int64(pid))
    }

    private mutating func add(_ key: ProcessKey, _ program: SeamProgram, under parent: ProcessKey) {
        records.append(Self.record(key, program, under: parent))
    }

    private static func record(
        _ key: ProcessKey,
        _ program: SeamProgram,
        under parent: ProcessKey
    ) -> ObservedProcess {
        ObservedProcess(
            key: key,
            source: .sampling,
            parent: .known(parent),
            ownerUserID: .known(501),
            executablePath: .known(ObservedString(program.path)),
            name: .known(ObservedString("example-tool")),
            signing: .known(program.signing),
            workingDirectory: .unknown(.notReported),
            responsible: .unknown(.notCovered),
            firstSeen: CoreBench.streamTime(0),
            lastSeen: CoreBench.streamTime(0),
            exit: nil
        )
    }
}
