// SPDX-License-Identifier: Apache-2.0

import SightNet

/// Everything the evaluator reads about one new flow: who is behind it, where it goes and over what.
public struct FlowKey: Sendable, Equatable, Codable {
    /// Who is behind the flow.
    public var actor: FlowActor

    /// Where it goes: its names, sorted into bound and claimed, the remote end and the direction.
    public var destination: FlowDestination

    /// The protocol it runs over.
    public var transport: Transport

    /// Whether the actor is a browser, whose history Sight keeps nowhere (`docs/decisions.md` #98). Nothing about
    /// newness is then scored or said: every site would look new at every visit.
    ///
    /// True only for a program outside every session whose verified signature is on the list of browsers. False
    /// wherever that is not known, so that nothing is gained by passing for a browser.
    public var historyIsNotKept: Bool

    /// Whether it is another account's, as `OtherAccountRule` tells it. False wherever that is not known. Sight shows
    /// such a flow and applies no limit to it.
    public var isOtherAccount: Bool

    /// Makes a flow key. The two facts have no default, so that every caller must ask for them: `isOtherAccount` is
    /// `OtherAccountRule`'s answer.
    public init(
        actor: FlowActor,
        destination: FlowDestination,
        transport: Transport,
        historyIsNotKept: Bool,
        isOtherAccount: Bool
    ) {
        self.actor = actor
        self.destination = destination
        self.transport = transport
        self.historyIsNotKept = historyIsNotKept
        self.isOtherAccount = isOtherAccount
    }
}

extension FlowKey {
    /// Whether this is a browser's own flow. The mark is read only for an app with a signature, so that one given for
    /// a session or for macOS lets nothing off.
    var isBrowsers: Bool {
        guard historyIsNotKept, case .app = actor.reference?.kind else { return false }
        return true
    }
}
