// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet

/// A hold that ended: which one, how, when and which flows it still held. Every hold leaves exactly one, and it may be
/// journaled as it is (`HoldRecord`).
public struct HoldEnd: Sendable, Equatable, Codable {
    /// The hold.
    public let hold: HoldID

    /// Its first flow, which stands for them all: they share its actor, its destination and the kind of reason.
    public let record: HoldRecord

    /// The flows that still waited. Each gets the ending's verdict.
    public let flows: [ConnectionID]

    /// How many flows joined it in all, with those the program gave up on.
    public let joined: Int

    /// How it ended.
    public let ending: HoldEnding

    /// When it ended. One that nobody answered ended at its deadline, however late that was noticed.
    public let ended: HoldMoment

    /// Whether the prompt ever named it. If not, nobody was asked.
    public let wasShown: Bool

    init(_ waiting: WaitingHold, _ ending: HoldEnding, at moment: HoldMoment) {
        hold = waiting.id
        record = HoldRecord(waiting.first)
        flows = waiting.flows.map(\.id)
        joined = waiting.joined
        self.ending = ending
        ended = moment
        wasShown = waiting.shown != nil
    }
}
