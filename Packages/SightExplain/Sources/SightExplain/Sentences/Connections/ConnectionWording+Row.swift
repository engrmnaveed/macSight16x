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
        case let .flowing(flowing): flowingRow(flowing)
        case let .held(held): heldRow(held)
        case let .stopped(reason): stoppedRow(reason)
        }
        return Sentence(body: body)
    }

    private func flowingRow(_ flowing: ConnectionForm.Flowing) -> String {
        if let row = notKeptRow(flowing) {
            return row
        }
        let helper = helperTool.map { Subject.bracketedToolPhrase($0, context: context) }
        switch flowing {
        case .new:
            return newRow(helper: helper)
        case .talking:
            return SentenceKey.talkingToRow.text(rowDestination)
        case let .lastSeen(when):
            return FlowingRowKey.lastSeenTalkingTo.text(rowDestination, when)
        case .downloaded, .sent, .received, .sentAndReceived:
            return amountRow(flowing)
        case .nothing:
            let key: any WordsKey = isNeutral ? NeutralRowKey.hadNothingSentOrReceived : FlowingRowKey.madeConnections
            return key.text(count.phrase, rowDestination)
        case .talked:
            guard let helper else { return FlowingRowKey.talkedTo.text(rowDestination) }
            let key: any WordsKey = isNeutral ? NeutralRowKey.toolTalkedTo : FlowingRowKey.toolContacted
            return key.text(helper, rowDestination)
        }
    }

    /// A first contact's row: B4's "A tool it ran (npx) made first contact", or in the neutral family "Talked to
    /// 192.168.1.20 for the first time".
    private func newRow(helper: String?) -> String {
        switch (helper, isNeutral) {
        case let (helper?, false): FlowingRowKey.toolMadeFirstContact.text(helper)
        case (nil, false): FlowingRowKey.madeFirstContact.text()
        case let (helper?, true): NeutralRowKey.toolTalkedToForTheFirstTime.text(helper, rowDestination)
        case (nil, true): NeutralRowKey.talkedToForTheFirstTime.text(rowDestination)
        }
    }

    /// A row with an amount, which the columns show: "Sent data to GitHub", or in the neutral family "Talked to
    /// 192.168.1.20 and sent data".
    private func amountRow(_ flowing: ConnectionForm.Flowing) -> String {
        switch (flowing, isNeutral) {
        case let (.downloaded(size), false):
            // An amount is known only when the grouper followed every connection, so the count is a count of distinct
            // connections (`Burst.untracked` is zero).
            let count = burst.connections
            let key = Plural.key(for: count, one: FlowingRowKey.downloadedConnection, other: .downloadedConnections)
            return key.text(size, context.formatter.count(count))
        case (.sent, false):
            return FlowingRowKey.sentDataTo.text(rowDestination)
        case (.received, false):
            return FlowingRowKey.receivedDataFrom.text(rowDestination)
        case (.sentAndReceived, _):
            return FlowingRowKey.exchangedData.text(rowDestination)
        case (.sent, true):
            return NeutralRowKey.talkedToAndSentData.text(rowDestination)
        case (.downloaded, true), (.received, true):
            return NeutralRowKey.talkedToAndReceivedData.text(rowDestination)
        case (.new, _), (.talking, _), (.lastSeen, _), (.nothing, _), (.talked, _):
            return FlowingRowKey.talkedTo.text(rowDestination)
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

    private func stoppedRow(_ reason: ReasonCode?) -> String {
        if let row = notKeptStoppedRow(reason) {
            return row
        }
        let outsideScope = reason == .lockdown
        guard isNeutral else {
            return (outsideScope ? HeldRowKey.triedToReachOutsideScope : .triedToReach).text(rowDestination)
        }
        return (outsideScope ? NeutralRowKey.hadOutsideScope : .had).text(count.phrase, rowDestination)
    }
}
