// SPDX-License-Identifier: Apache-2.0

/// The words of a flowing line on a day whose sources see that a connection was open and no more
/// (`ConnectionVerb.connected`; `ConnectedKey`).
extension ConnectionWording {
    /// The sentence at 1× and 16×, or `nil` where the usual words serve: on a day whose sources count what a connection
    /// carries, and for a line with an amount, which no source of such a day gives.
    func connectedBody(_ flowing: ConnectionForm.Flowing, actor: String, through: Bool) -> String? {
        guard verb == .connected else { return nil }
        return switch flowing {
        case .talking where isNotKept:
            ConnectedKey.isOnline.text(actor)
        case .talking:
            ConnectedKey.isConnectedTo.text(actor, destination)
        case let .lastSeen(when) where isNotKept:
            ConnectedKey.lastSeenOnline.text(actor, when)
        case let .lastSeen(when):
            ConnectedKey.lastSeenConnectedTo.text(actor, destination, when)
        case .talked:
            wasConnected(actor: actor, through: through)
        case .new:
            wasConnectedForTheFirstTime(through: through)
        case .downloaded, .sent, .received, .sentAndReceived, .nothing:
            nil
        }
    }

    /// Connections that are over, in the helper form at 1× when one tool an agent ran made every one.
    private func wasConnected(actor: String, through: Bool) -> String {
        if !through, let helper {
            return isNotKept ? ConnectedKey.toolWasOnline.text(helper.agent, helper.tool)
                : ConnectedKey.toolWasConnectedTo.text(helper.agent, helper.tool, destination)
        }
        return isNotKept ? ConnectedKey.wasOnline.text(actor) : ConnectedKey.wasConnectedTo.text(actor, destination)
    }

    /// A first contact, after "New:". One that is not kept is never one (`Destination.keepsNothing`).
    private func wasConnectedForTheFirstTime(through: Bool) -> String {
        if !through, let helper {
            return ConnectedKey.toolWasConnectedToForTheFirstTime.text(helper.agent, helper.tool, destination)
        }
        return ConnectedKey.wasConnectedToForTheFirstTime.text(actor(atStart: false, through: through), destination)
    }
}
