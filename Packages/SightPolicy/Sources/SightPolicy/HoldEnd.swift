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

    /// Whether the person was asked: the prompt named it for its whole countdown and could be seen all that time, or
    /// they ended it themselves, by an answer on a prompt that named or listed it, or by a pause. If not, nobody was
    /// asked, or not for as long as they should have been, or their answer to another hold covered this one before the
    /// prompt had told them of it.
    public let wasShown: Bool

    /// Makes the end of a hold. `wasDrawn` says whether the prompt an answer was given on had it, and is for an ending
    /// of the person's only.
    init(_ waiting: WaitingHold, _ ending: HoldEnding, at moment: HoldMoment, wasDrawn: Bool = true) {
        hold = waiting.id
        record = HoldRecord(waiting.first)
        flows = waiting.flows.map(\.flow)
        joined = waiting.joined
        self.ending = ending
        ended = moment
        wasShown = ending.isPersons ? wasDrawn : waiting.wasAsked(by: moment.steady)
    }

    /// When it ended, where that may be stored, or `nil` where its place is not kept: a browser.
    ///
    /// One Keep stopped can end a web view's hold and its app's, at one and the same moment. The app's record says
    /// where the app went, so that moment, stored for both, would say where the web view did (`docs/decisions.md` #98).
    public var endedToStore: PolicyTime? {
        record.place == .notKept ? nil : ended.wall
    }
}
