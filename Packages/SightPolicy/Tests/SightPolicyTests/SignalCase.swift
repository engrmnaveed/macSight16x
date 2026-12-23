// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy

/// Small tables, flows and facts for the tests of the signals, on the fixture's knowledge base.
enum SignalCase {
    /// Facts under which no measured signal counts.
    static let quiet = SignalFacts(
        sentBytes: .known(0),
        localDevicesInLastMinute: .known(0),
        screenIsLocked: .known(false),
        idleTime: .known(.zero)
    )

    /// Facts none of which is known.
    static let nothingKnown = SignalFacts(
        sentBytes: .unknown(.notReported),
        localDevicesInLastMinute: .unknown(.notReported),
        screenIsLocked: .unknown(.notReported),
        idleTime: .unknown(.notReported)
    )

    /// An address no block of the fixture's knowledge base holds.
    static let elsewhere = Address.v4("203.0.113.7")

    /// An address in the code host's block.
    static let atCodeHost = Address.v4("198.51.100.9")

    static func name(_ text: String) -> KnownDestination {
        .name(TableFixture.observed(text))
    }

    static func service(_ key: String) -> KnownDestination {
        .service(try! ServiceKey(key))
    }

    /// The table of a policy that gives the fixture's agent and its app a scope each, with a history.
    static func table(
        agent: Set<KnownDestination> = [],
        app: Set<KnownDestination> = [],
        mac: Set<KnownDestination> = [],
        usual: [ActorRef: UInt64] = [:],
        suffixesKnown: Bool = true
    ) -> DecisionTable {
        let compiler = PolicyCompiler(
            registry: TableFixture.registry,
            classes: TableFixture.classes,
            suffixes: suffixesKnown ? TableFixture.suffixes : .notRead
        )
        return try! compiler.compile(
            CompileCase.policy(scopes: [
                CompileCase.scope(1),
                CompileCase.scope(2, owner: TableFixture.appActor),
            ]),
            history: DestinationHistory(
                byActor: [Fixture.agentActor: agent, TableFixture.appActor: app],
                onThisMac: mac,
                usualUpload: usual
            )
        )
    }

    static func session(
        _ root: SessionRoot = Fixture.root,
        kind: FlowActor.AgentKind = .agent
    ) -> FlowActor {
        .session(try! FlowActor.Session(root: root, kind: kind, chain: .none, project: .unknown(.notReported)))
    }

    static let app = FlowActor.app(signature: TableFixture.app)

    static func flow(
        _ destination: FlowDestination,
        from actor: FlowActor = session(),
        historyIsNotKept: Bool = false
    ) -> FlowKey {
        FlowKey(
            actor: actor,
            destination: destination,
            transport: .tcp,
            historyIsNotKept: historyIsNotKept,
            isOtherAccount: false
        )
    }

    static func signals(
        _ destination: FlowDestination,
        from actor: FlowActor = session(),
        facts: SignalFacts = quiet,
        in table: DecisionTable = table()
    ) -> FlowSignals {
        PolicyEvaluator(table).signals(for: flow(destination, from: actor), facts: facts)
    }
}

extension TableHeader {
    /// The same header with another mode or other flags.
    func with(
        mode: Mode? = nil,
        suffixListNotKnown: Bool? = nil,
        knownShed: Bool? = nil,
        usualUploadsShed: Bool? = nil
    ) -> TableHeader {
        TableHeader(
            generation: generation,
            knowledgeBase: knowledgeBase,
            registry: registry,
            mode: mode ?? self.mode,
            settings: settings,
            allAgentsPaused: allAgentsPaused,
            suffixListNotKnown: suffixListNotKnown ?? self.suffixListNotKnown,
            knownShed: knownShed ?? self.knownShed,
            usualUploadsShed: usualUploadsShed ?? self.usualUploadsShed,
            sessionsShed: sessionsShed
        )
    }
}
