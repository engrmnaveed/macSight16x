// SPDX-License-Identifier: Apache-2.0

import SightPolicy

extension ConnectionWording {
    /// The row's phrase at 4×, beside the actor's name (B4): the 1× sentence without its subject and its lead, with the
    /// amounts left to the row's Sent and Received columns, and a held or stopped line's destination left to its
    /// Destination column. A held line says "at least" for an amount a gap may have left short.
    ///
    /// The row's Actor column is the view's. A subject that does not act (`Subject.acts`) is still to be named there as
    /// the 1× sentence names it, never as the agent.
    func row(_ form: ConnectionForm) -> Sentence {
        let body = switch form {
        case let .flowing(flowing):
            flowingRow(flowing)
        case let .held(held):
            heldRow(held)
        case let .stopped(reason):
            (reason == .lockdown ? HeldRowKey.triedToReachOutsideScope : HeldRowKey.triedToReach).text(rowDestination)
        }
        return Sentence(body: body)
    }

    private func flowingRow(_ flowing: ConnectionForm.Flowing) -> String {
        let helper = helperTool.map { Subject.toolPhrase($0, context: context) }
        switch flowing {
        case .new:
            return helper.map { FlowingRowKey.toolMadeFirstContact.text($0) } ?? FlowingRowKey.madeFirstContact.text()
        case .talking:
            return SentenceKey.talkingToRow.text(rowDestination)
        case let .lastSeen(time):
            return FlowingRowKey.lastSeenTalkingTo.text(rowDestination, time)
        case let .downloaded(size):
            // An amount is known only when the grouper followed every connection, so the count is a count of distinct
            // connections (`Burst.untracked` is zero).
            let count = burst.connections
            let key = Plural.key(for: count, one: FlowingRowKey.downloadedConnection, other: .downloadedConnections)
            return key.text(size, context.formatter.count(count))
        case .sent:
            return FlowingRowKey.sentDataTo.text(rowDestination)
        case .received:
            return FlowingRowKey.receivedDataFrom.text(rowDestination)
        case .sentAndReceived:
            return FlowingRowKey.sentAndReceivedData.text(rowDestination)
        case .nothing:
            return FlowingRowKey.nothingSentOrReceived.text(rowDestination)
        case .talked:
            return helper.map { FlowingRowKey.toolContacted.text($0, rowDestination) }
                ?? FlowingRowKey.talkedTo.text(rowDestination)
        }
    }

    private func heldRow(_ held: ConnectionForm.Held) -> String {
        let key: HeldRowKey = switch held.outcome {
        case .waiting: .triedToSendWaiting
        case .keptStopped: .triedToSendKeptStopped
        case .stoppedAtTimeout: .triedToSendStoppedAtTimeout
        case .allowedOnce: .triedToSendAllowedOnce
        case .allowedForSession: .triedToSendAllowedForSession
        case .addedToScope: .triedToSendAddedToScope
        case .notKnown: .triedToSend
        }
        return key.text(heldAmount(held.amount, atLeast: true))
    }
}
