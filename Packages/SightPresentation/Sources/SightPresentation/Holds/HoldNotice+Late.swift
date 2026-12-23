// SPDX-License-Identifier: Apache-2.0

import SightExplain
import SightPolicy

extension HoldNotice {
    /// What to say of a hold that nobody's answer ended, though the person gave one, or `nil` where it came to what
    /// they asked for. That nothing was added or allowed is true once the change was taken back; where it could not
    /// be, the panel says that instead.
    static func late(_ ending: HoldEnding, _ answered: HoldChoice) -> HoldNotice? {
        switch ending {
        case .keptStopped, .allowedOnce, .allowedForSession, .addedToScope, .stoppedByPause: nil
        case .timedOut(.stop), .noApp(.stop), .noRoom(.stop): stopped(answered)
        case .timedOut(.pass), .noApp(.pass), .noRoom(.pass): wentThrough(answered)
        }
    }

    private static func stopped(_ answered: HoldChoice) -> HoldNotice? {
        switch answered {
        case .keepStopped: nil
        case .allowOnce: .alreadyStopped
        case .allowForSession: .alreadyStoppedNotForSession
        case .addToScope: .alreadyStoppedNotAdded
        }
    }

    private static func wentThrough(_ answered: HoldChoice) -> HoldNotice? {
        switch answered {
        case .keepStopped: .alreadyWentThrough
        case .allowOnce: nil
        case .allowForSession: .alreadyWentThroughNotForSession
        case .addToScope: .alreadyWentThroughNotAdded
        }
    }
}
