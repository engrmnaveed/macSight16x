// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightPolicy

/// The person's answer on the hold prompt: what they chose, and the prompt as it was drawn when they did.
///
/// It carries the whole prompt because the answer has to say what the person saw: an Allow once lets go the flows this
/// prompt has and none that came since, and the record of any answer counts the flows it had not drawn as not shown
/// (`HoldResolution`). It can name the site a browser's hold is about, so it is kept no longer than the answer takes,
/// and never stored or logged (`docs/decisions.md` #98).
///
/// Only `HoldPanel` makes one, from a click that counts.
public struct PromptAnswer: Sendable, Equatable {
    /// The prompt as it was drawn.
    public let prompt: HoldPrompt

    /// What the person chose. The prompt offers it.
    public let choice: HoldChoice

    /// What the step for the scope named, for an Add to scope alone. It adds this or nothing (`HoldAnswering`): the
    /// prompt does not carry it, since it depends on what the policy is compiled with, which can change meanwhile.
    public let adding: AnswerTarget?
}
