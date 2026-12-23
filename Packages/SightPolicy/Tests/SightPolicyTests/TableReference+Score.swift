// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy

/// The score of policy-engine §4 in the plain evaluator, and the signals a session around the flow's own is scored on.
extension TableReference {
    /// The points of policy-engine §4 and what they map to, written out once more.
    func scored(_ signals: FlowSignals) -> Verdict {
        let points = [
            signals.autonomy != nil ? 2 : 0,
            signals.newForActor == .new ? 2 : 0,
            signals.newForMac == .new ? 1 : 0,
            signals.movesDataOut ? 3 : 0,
            signals.bareAddress != nil ? 2 : 0,
            signals.unrecognized != nil ? 1 : 0,
            signals.upload != nil ? 3 : 0,
            signals.unusualPort != nil ? 1 : 0,
            signals.localDevices != nil ? 2 : 0,
            signals.isAway ? 1 : 0,
            signals.lowering != nil ? -2 : 0,
        ].reduce(0, +)
        if points >= table.header.settings.holdFrom {
            return .hold
        }
        return points >= table.header.settings.noteFrom ? .note : .pass
    }

    /// The flow's signals as the member's own: another agent's history and usual upload are its own.
    func signals(_ member: Member, _ asked: Asked) -> FlowSignals {
        guard let root = member.root, member.actor != asked.own.actor else { return asked.signals }
        let session = try! FlowSession(root: root, kind: .agent, chain: .none, project: .unknown(.notReported))
        let read = signals(
            for: FlowKey(
                actor: .session(session),
                destination: asked.destination,
                transport: .tcp,
                historyIsNotKept: false,
                isOtherAccount: false
            ),
            facts: SignalFacts(
                sentBytes: asked.signals.sentBytes,
                localDevicesInLastMinute: .unknown(.notReported),
                screenIsLocked: .unknown(.notReported),
                idleTime: .unknown(.notReported)
            )
        )
        return FlowSignals(
            autonomy: asked.signals.autonomy,
            newForActor: read.newForActor,
            newForMac: read.newForMac,
            historyIsWhole: asked.signals.historyIsWhole,
            movesDataOut: asked.signals.movesDataOut,
            bareAddress: asked.signals.bareAddress,
            unrecognized: asked.signals.unrecognized,
            sentBytes: asked.signals.sentBytes,
            upload: read.upload,
            unusualPort: asked.signals.unusualPort,
            localDevices: asked.signals.localDevices,
            isAway: asked.signals.isAway,
            lowering: asked.signals.lowering
        )
    }
}
