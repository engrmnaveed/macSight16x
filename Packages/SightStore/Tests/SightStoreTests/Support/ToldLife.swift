// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
@testable import SightFlows
@testable import SightStore
import Testing

/// One life of Sight as its real session engine has it: a program the person said is an agent, which runs already when
/// Sight starts, and a tool it started. Two of them, one after the other, are a restart of Sight: the second engine
/// knows nothing of what the first one said.
struct ToldLife {
    /// The signature the person's answer is kept by. Invented.
    static let signature = ProgramSignature(storedTeam: "EXAMPLETM1", storedIdentifier: "com.example.told")!

    /// The process that runs the agent, and the tool it started: both there before Sight first starts.
    static let root = key(4000, startedAt: -200)
    static let tool = key(4100, startedAt: -100)

    /// The session of that agent, whatever copy of its program the process runs.
    static let session = SessionRoot(process: root, agent: AgentKey(toldFor: signature), rule: .codeSignature)

    let seam: SessionSeam<ToldRecognizer>

    /// An agent that runs already when Sight starts, and a tool it started.
    struct Agent {
        var root = ToldLife.root
        var tool = ToldLife.tool
        /// Where its program is, and whose it is.
        let path: String
        var signature = ToldLife.signature
        /// Whether the provider can read a signature at all. No provider says today that it cannot.
        var isSignatureCovered = true
        /// The users that the agent and its tool run as.
        var owner: UInt32 = 501
        var toolOwner: UInt32 = 501
    }

    /// Sight starts while the process runs the program at a path.
    init(rootAt path: String, now: Double = 0) throws {
        seam = try Self.seam(of: [Agent(path: path)], ToldRecognizer(.empty, answers: [Self.signature: .agent]), now)
    }

    /// What the engine knows once Sight has started while these agents run.
    static func seam(
        of agents: [Agent],
        _ recognizer: ToldRecognizer,
        _ now: Double = 0
    ) throws -> SessionSeam<ToldRecognizer> {
        var seam = try SessionSeam(engine: SessionEngine(
            recognizer: recognizer,
            began: StoreBench.streamTime(now),
            home: #require(ProjectRule(home: "/Users/example")),
            startsAreExact: false
        ))
        for agent in agents {
            records(of: agent, now).forEach { seam.apply(.appeared($0)) }
        }
        seam.apply(.resynchronized)
        seam.settle()
        return seam
    }

    /// What the provider tells of an agent and of its tool, once it finds them.
    static func records(of agent: Agent, _ now: Double) -> [ObservedProcess] {
        let launchd = ProcessKey(pid: 1, startMicroseconds: 1_795_000_000_000_000)
        var records = [
            record(agent.root, of: launchd, at: agent.path, agent.signature, now),
            record(agent.tool, of: agent.root, at: "/usr/bin/curl", nil, now),
        ]
        (records[0].ownerUserID, records[1].ownerUserID) = (.known(agent.owner), .known(agent.toolOwner))
        if !agent.isSignatureCovered {
            for index in records.indices {
                records[index].signing = .unknown(.notCovered)
            }
        }
        return records
    }

    /// What the engine says of the tool's connections.
    var answer: ProcessAnswer? {
        FlowAnswer(of: Self.tool, from: seam).answer
    }

    /// A process by its pid and when it started, in seconds of the pipeline's clock.
    static func key(_ pid: Int32, startedAt seconds: Double) -> ProcessKey {
        let started = StoreBench.streamTime(seconds).timeIntervalSince1970
        return ProcessKey(pid: pid, startMicroseconds: Int64(started * 1_000_000))
    }

    private static func record(
        _ key: ProcessKey,
        of parent: ProcessKey,
        at path: String,
        _ signature: ProgramSignature?,
        _ now: Double
    ) -> ObservedProcess {
        ObservedProcess(
            key: key,
            source: .sampling,
            parent: .known(parent),
            ownerUserID: .known(501),
            executablePath: .known(ObservedString(path)),
            name: .unknown(.notReported),
            signing: .known(SigningIdentity(
                signingIdentifier: signature?.signingIdentifier ?? ObservedString("com.example.platform"),
                teamIdentifier: signature?.team,
                isPlatformBinary: signature == nil,
                isAdHoc: false,
                validity: .anchoredToApple
            )),
            workingDirectory: .unknown(.notReported),
            responsible: .unknown(.notCovered),
            firstSeen: StoreBench.streamTime(now),
            lastSeen: StoreBench.streamTime(now),
            exit: nil
        )
    }
}

extension FlowAnswer {
    /// What the pipeline would be told of a process, read as it reads it: the seam's answer, the records it rests on,
    /// and nothing in between.
    init(of process: ProcessKey, from seam: SessionSeam<ToldRecognizer>) {
        var records: [ObservedProcess] = []
        var next: ProcessKey? = process
        while let key = next, records.count < 32, let record = seam.engine.table.process(key) {
            records.append(record)
            next = if case let .known(parent) = record.parent {
                parent
            } else {
                nil
            }
        }
        let answer = seam.attribution(of: process)
        self.init(answer, records, answer, of: process)
    }
}
