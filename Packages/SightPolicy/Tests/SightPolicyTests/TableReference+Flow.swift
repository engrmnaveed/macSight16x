// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy

/// The plain evaluator's verdict alone, for tests of what a table's entries mean.
extension TableReference {
    /// An actor and a destination.
    struct Flow {
        let actor: ActorRef
        /// The agent's session; one no table holds where none is given.
        var session: SessionRoot?
        let destination: FlowDestination
    }

    /// The verdict on a flow whose signals are always the same: an agent's, to a destination that is not new and that
    /// Sight does not recognize, which scores a Note. A test of what a table's entries mean then does not turn on the
    /// table's history, and an entry on anywhere lets the flow through whatever the scope's setting for something new.
    func verdict(_ flow: Flow) -> Verdict {
        let actor: FlowActor = switch flow.actor.kind {
        case let .agent(key): .session(try! FlowSession(
                root: flow.session
                    ?? SessionRoot(process: Fixture.root.process, agent: key, rule: .codeSignature),
                kind: .agent,
                chain: .none,
                project: .unknown(.notReported)
            ))
        case let .app(signature): .app(signature: signature)
        case .system: .system(strength: .observed)
        }
        let key = SignalCase.flow(flow.destination, from: actor)
        let notNew = FlowSignals(
            autonomy: .agent,
            newForActor: .notNew,
            newForMac: .notNew,
            historyIsWhole: true,
            movesDataOut: false,
            bareAddress: nil,
            unrecognized: .noService,
            sentBytes: .known(0),
            upload: nil,
            unusualPort: nil,
            localDevices: nil,
            isAway: false,
            lowering: nil
        )
        return decide(key, notNew, at: EvaluationMoment(time: TableFixture.issued)).verdict
    }
}
