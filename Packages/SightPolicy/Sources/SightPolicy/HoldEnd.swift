// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet

/// A hold that ended: which one, how, when and which flows it still held. Every hold leaves exactly one, which the
/// filter sends to the app as it is. All of it may be stored but the moment it ended: of that, only `endedToStore`.
public struct HoldEnd: Sendable, Equatable, Codable {
    /// The hold.
    public let hold: HoldID

    /// Its first flow, which stands for them all: they share its actor, its destination and the kind of reason.
    public let record: HoldRecord

    /// The flows that still waited. Each gets the ending's verdict.
    public let flows: [ConnectionID]

    /// How many flows joined it in all, with those the program gave up on. A flow that an Allow once left waiting is
    /// counted on the hold it waits on from then on.
    public let joined: Int

    /// How it ended.
    public let ending: HoldEnding

    /// When it ended. One that nobody answered ended at its deadline, however late that was noticed.
    public let ended: HoldMoment

    /// How many of `flows` the person was asked about. Of a hold they answered, those the prompt had drawn when they
    /// chose. Of one that nobody answered, all of them, if the prompt named it for its whole countdown and could be
    /// seen all that time.
    public let flowsShown: Int

    /// How many of its flows the person was not asked about. Of a hold they answered, those of `flows` that the prompt
    /// had not drawn yet when they chose: the flow had just joined it, or the hold itself had just come. Of one that
    /// nobody answered, every flow that joined it, unless they were asked about the hold.
    ///
    /// A flow in neither number needs no word on it: one that the program gave up on, and one that a pause stopped,
    /// which is the person's own act.
    public let flowsNotShown: Int

    /// Makes the end of a hold. `drawn` has the flows on the prompt an answer was given on, and is for an answer only.
    init(_ waiting: WaitingHold, _ ending: HoldEnding, at moment: HoldMoment, drawn: Set<ConnectionID> = []) {
        hold = waiting.id
        record = HoldRecord(waiting.first)
        flows = waiting.flows.map(\.flow)
        joined = waiting.joined
        self.ending = ending
        ended = moment
        switch ending {
        case .keptStopped, .allowedOnce, .allowedForSession, .addedToScope:
            flowsShown = flows.count(where: drawn.contains)
            flowsNotShown = flows.count - flowsShown
        case .stoppedByPause:
            flowsShown = 0
            flowsNotShown = 0
        case .timedOut, .noApp, .noRoom:
            let wasAsked = waiting.wasAsked(by: moment.steady)
            flowsShown = wasAsked ? flows.count : 0
            flowsNotShown = wasAsked ? 0 : joined
        }
    }

    /// When it ended, where that may be stored, or `nil` where its place is not kept: a browser.
    ///
    /// One Keep stopped can end a web view's hold and its app's, at one and the same moment. The app's record says
    /// where the app went, so that moment, stored for both, would say where the web view did (`docs/decisions.md` #98).
    public var endedToStore: PolicyTime? {
        record.place == .notKept ? nil : ended.wall
    }
}
