// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
@testable import SightFlows
import SightNet
import Testing

/// A made-up while with the real session seam before the real pipeline: processes start agents that start browsers that
/// start agents, change their programs and exit, signatures come late or never, the provider falls behind, the engine
/// may have hardly any memory, and the lists change in the middle of it. Everything in it comes from one seed.
struct SeamWorld {
    static let length = 150.0

    /// A connection as it truly is.
    struct Flow {
        var flow: MadeFlow
        let process: ProcessKey
        let opened: Double
        var isSighted = true
        var isOver = false
    }

    let seed: UInt64
    /// Whether the engine and the pipeline have the room they have in the app.
    let hasRoom: Bool
    /// Whether the lists, the registry and what the person said may change.
    let hasChanges: Bool
    var random: SeededGenerator
    var bench: CoreBench
    var processes: [ProcessKey: SeamProcess] = [:]
    /// The processes in the order they started.
    var order: [ProcessKey] = []
    var flows: [ConnectionID: Flow] = [:]
    var openFlows: [ConnectionID] = []

    // What is known and in use.
    var known = SeamKnowledge()
    var list = SeamList()
    /// The list each one that may be in use is.
    let lists: [BrowserList: SeamList]
    /// What is left to do of a change under way.
    var change: [Change] = []

    // The provider's streams, held to their contracts.
    var audit = ProcessStreamAudit(capabilities: .sampling, personUserID: 501)
    var flowAudit = ConnectionStreamAudit(capabilities: .sampling)
    /// The last moment the process stream said anything.
    var lastMoment = 0.0

    // What it notes on the way, for the checks.

    var checkedBatches = 0
    /// How many far ends of browsers' sessions were stored before anything said whose they were.
    var storedBeforeKnown = 0
    var changes = 0
    var resyncs = 0

    init(seed: UInt64) throws {
        self.seed = seed
        var random = SeededGenerator(seed: seed)
        hasRoom = seed.isMultiple(of: 2)
        hasChanges = seed % 4 >= 2
        lists = try Dictionary(uniqueKeysWithValues: SeamList.all.map { try ($0.browsers(), $0) })
        var limits = SessionEngineLimits()
        var flowLimits = FlowLimits()
        if !hasRoom {
            limits.exitedLimit = Int.random(in: 1 ... 6, using: &random)
            limits.keptAfterExit = .seconds(Int.random(in: 2 ... 30, using: &random))
            limits.memoryCapacity = Int.random(in: 3 ... 12, using: &random)
            limits.endedSessionLimit = Int.random(in: 0 ... 2, using: &random)
            if random.oneIn(2) {
                flowLimits = FlowLimits(
                    held: Int.random(in: 3 ... 12, using: &random), queue: 60, batch: 7, recentFarEnds: 5, ended: 5
                )
            }
        }
        bench = try CoreBench(browsers: list.browsers(), limits: flowLimits)
        bench.seam = try SessionSeam(engine: SessionEngine(
            recognizer: known.recognizer(),
            began: CoreBench.streamTime(-1000),
            home: #require(ProjectRule(home: "/Users/example")),
            startsAreExact: false,
            limits: limits
        ))
        bench.seam?.subscribe(1)
        self.random = random
        start()
    }

    /// Sight starts, with some processes there already.
    private mutating func start() {
        for _ in 0 ..< 6 {
            startProcess(isOpening: true)
        }
        look()
        send(.resynchronized)
        bench.seam?.settle()
        bench.subscribe()
        flowAudit.check(.lookedAt(CoreBench.streamTime(bench.now)))
        flowAudit.check(.resynchronized)
        bench.core.subscribedToSessions(streamTime: CoreBench.streamTime(bench.now), at: bench.moment)
        tellSessions()
    }

    /// Plays it to its end.
    mutating func run() throws {
        while bench.now < Self.length {
            bench.pass(random.seconds(0.25 ... 3))
            for _ in 0 ..< Int.random(in: 0 ... 2, using: &random) {
                startProcess()
            }
            // A connection can be reported before the process that made it.
            let isFlowFirst = random.oneIn(2)
            if isFlowFirst {
                lookAtFlows()
            }
            if random.oneIn(40) {
                resync()
            } else {
                look(isBusy: true)
            }
            // The stream goes quiet, as it does well before a process is asked about.
            bench.seam?.settle()
            if !isFlowFirst {
                lookAtFlows()
            }
            try goOnChanging()
            tellSessions()
            bench.tick()
            checkBatches()
        }
    }

    /// Lets it come to rest: what can still be learned is, and everything held is written.
    mutating func settle() throws {
        while !change.isEmpty {
            try takeChange()
        }
        // Thirty seconds for the latest signature, fifteen for what is held, and the final answers after them.
        for _ in 0 ..< 80 {
            bench.pass(1)
            look()
            bench.seam?.settle()
            tellSessions()
            bench.tick()
            checkBatches()
        }
        bench.commit()
        checkBatches()
    }

    private mutating func tellSessions() {
        while bench.core.canReadSessions, let event = bench.seam?.next(for: 1) {
            bench.tell(event)
        }
    }

    // MARK: - Its own streams

    /// How often the provider's streams broke their contracts, which would make the world worth nothing.
    var violations: String {
        "\(audit.violations.prefix(3)) \(flowAudit.violations.prefix(3))"
    }

    var keepsItsContracts: Bool {
        audit.violations.isEmpty && flowAudit.violations.isEmpty
    }
}
