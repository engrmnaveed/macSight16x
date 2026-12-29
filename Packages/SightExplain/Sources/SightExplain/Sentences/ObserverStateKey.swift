// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The words for what Sight's looking is doing now, a whole sentence for each state (`WordsKey` says how they are
/// looked up; `Sentence.observing(_:now:context:)` which is said). All are proposals, listed in
/// `docs/engineering/views.md` §13.15.
enum ObserverStateKey: WordsKey {
    /// "Sight isn't looking right now, so anything since 10:01 may be missing here."
    case offSince
    /// "Sight isn't looking right now, so this may not be everything."
    case off
    /// "Sight's look is taking longer than it should, so anything since 10:01 may be missing here."
    case stuckSince
    /// "Sight's look is taking longer than it should, so this may not be everything."
    case stuck
    /// "Sight's look is late, so anything since 10:01 may be missing here."
    case behindSince
    /// "Sight's look is late, so this may not be everything."
    case behind
    /// "Sight couldn't see what's running when it last looked, so anything since 10:01 may be missing here."
    case notObservingSince
    /// "Sight couldn't see what's running when it last looked, so this may not be everything."
    case notObserving
    /// "Sight stopped its latest look at the most it reads at once, so this may not be everything."
    case behindCap
    /// "Sight has just started looking, so this may not be everything yet."
    case starting

    // swiftlint:disable:next function_body_length
    func resource(_ first: String, _: String, _: String, _: String) -> LocalizedStringResource {
        switch self {
        case .offSince:
            LocalizedStringResource(
                "Sight isn't looking right now, so anything since \(first) may be missing here.",
                comment: "Beside a day's activity. 'Here' is the page. The argument is a time: '10:01'."
            )
        case .off:
            LocalizedStringResource(
                "Sight isn't looking right now, so this may not be everything.",
                comment: "Beside a day's activity. 'This' is what the page shows."
            )
        case .stuckSince:
            LocalizedStringResource(
                "Sight's look is taking longer than it should, so anything since \(first) may be missing here.",
                comment: "Sight looks at the Mac every few seconds, and one look hasn't ended. Argument: a time."
            )
        case .stuck:
            LocalizedStringResource(
                "Sight's look is taking longer than it should, so this may not be everything.",
                comment: "Sight looks at the Mac every few seconds, and its first look hasn't ended."
            )
        case .behindSince:
            LocalizedStringResource(
                "Sight's look is late, so anything since \(first) may be missing here.",
                comment: "Sight looks at the Mac every few seconds, and is late, as after sleep. Argument: a time."
            )
        case .behind:
            LocalizedStringResource(
                "Sight's look is late, so this may not be everything.",
                comment: "Sight looks at the Mac every few seconds, and its first look is late."
            )
        case .notObservingSince:
            LocalizedStringResource(
                """
                Sight couldn't see what's running when it last looked, \
                so anything since \(first) may be missing here.
                """,
                comment: "Sight's latest look at the Mac failed. The argument is the time of the last that worked."
            )
        case .notObserving:
            LocalizedStringResource(
                "Sight couldn't see what's running when it last looked, so this may not be everything.",
                comment: "Sight's latest look at the Mac failed, and none before it had worked."
            )
        case .behindCap:
            LocalizedStringResource(
                "Sight stopped its latest look at the most it reads at once, so this may not be everything.",
                comment: "Sight reads up to a fixed number of programs and connections in one look, and reached it."
            )
        case .starting:
            LocalizedStringResource(
                "Sight has just started looking, so this may not be everything yet.",
                comment: "In the first seconds, before Sight has finished its first look at the Mac."
            )
        }
    }
}
