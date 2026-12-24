// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightPolicy
import SightUI

/// What VoiceOver was told of the hold that is drawn (`HoldPromptFeed`): of the hold itself once, as it comes where it
/// can be seen, and once more when little time is left. A covering or a move says nothing, since any program may cause
/// one as often as it likes.
struct HoldTold {
    /// When little time is left: ten seconds before a hold ends by itself.
    static let nearEnd: Int64 = 10 * PolicyTime.microsecondsPerSecond

    /// The hold it was told of last, and whether it was told that little time is left.
    private var hold: HoldID?
    private var isNearEnd = false

    /// What there is to say now of a hold that can be seen, or `nil`.
    mutating func words(
        for prompt: HoldPrompt,
        _ content: HoldPromptContent,
        _ state: HoldPromptState,
        at now: Int64
    ) -> String? {
        let isNearEndNow = prompt.deadline.since(now) <= Self.nearEnd
        guard hold == prompt.hold else {
            hold = prompt.hold
            isNearEnd = isNearEndNow
            return content.announcement(countdown: state.countdown)
        }
        guard isNearEndNow, !isNearEnd else { return nil }
        isNearEnd = true
        return state.countdown.spoken
    }
}
