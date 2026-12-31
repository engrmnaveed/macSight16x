// SPDX-License-Identifier: Apache-2.0

import Foundation

public extension Sentence {
    /// What a page says beside a day of what its source is doing now: "Sight's look is late, so anything since 10:01
    /// may be missing here." `nil` for a source that looks when it should. The approved wording is in views.md §13.15.
    ///
    /// Each says what is so of Sight's looking, and then only that something may be missing. A look sees what is there
    /// as it looks, so none says that anything was missed, that nothing happened, or why a look did not come: a Mac
    /// that wakes reads as a late look, never as a time in which Sight was not running (`../decisions.md` #187). None
    /// promises when it is over, since a look can wait on the system for good.
    ///
    /// The time is that of the latest look that finished (`ObserverState.since`), with its day where that is not
    /// today's. One ahead of `now`, as after the Mac's clock was put back, is not said. A look that stopped at a limit
    /// did finish, and before the first there is no time, so those two states have none.
    static func observing(_ state: ObserverState, now: Date, context: SentenceContext) -> Sentence? {
        let since = state.since
            .flatMap { $0 <= now ? WhenPhrase.since($0, now: now, formatter: context.formatter) : nil }
        let text: String? = switch state.activity {
        case .off: words(.offSince, since, without: .off)
        case .stuck: words(.stuckSince, since, without: .stuck)
        case .behind: words(.behindSince, since, without: .behind)
        case .notObserving: words(.notObservingSince, since, without: .notObserving)
        case .behindCap: ObserverStateKey.behindCap.text()
        case .starting: ObserverStateKey.starting.text()
        case .observing: nil
        }
        return text.map { Sentence(body: $0) }
    }

    /// The words with a time, or those without where there is none to say.
    private static func words(_ key: ObserverStateKey, _ since: String?, without: ObserverStateKey) -> String {
        since.map { key.text($0) } ?? without.text()
    }
}
