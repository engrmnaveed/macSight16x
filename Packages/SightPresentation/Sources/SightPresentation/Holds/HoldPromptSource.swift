// SPDX-License-Identifier: Apache-2.0

import SightExplain
import SightPolicy

/// What the hold prompt's feed asks of whoever has the policy (`HoldPromptFeed`): the app's link to the filter in the
/// live product (M3-14), and memory alone in demo mode (`DemoHoldSource`).
///
/// What an answer or a pause does to the holds comes back as a change of the feed's queue (`HoldPromptFeed.update`).
@MainActor
public protocol HoldPromptSource: AnyObject {
    /// This moment, on the clocks the holds are timed with.
    var now: HoldMoment { get }

    /// The words of a prompt, or `nil` where none can be made of what the app knows. They are made with the compiler
    /// that an answer is carried out with, so that a step for the scope names what the answer adds.
    func words(of prompt: HoldPrompt) -> HoldText?

    /// Carries out an answer the person gave at a moment (`HoldAnswering`).
    func carryOut(_ answer: PromptAnswer, at moment: HoldMoment) async -> HoldAnswering.Result

    /// Pauses an actor, as the person asked at a moment.
    func pause(_ actor: ActorRef, at moment: HoldMoment)
}
