// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightExplain

/// What the model of updates is told, and what it asks for. `docs/engineering/views.md` §19.1 has what an updater has
/// to keep to.
public extension UpdateModel {
    /// Something that happened: in the app, by the person, or at the updater.
    enum Event: Sendable, Hashable {
        /// The app was opened.
        case launched
        /// The person was told what a check sends: they pressed "Done" on the last screen of the first run, or the app
        /// was opened by someone who had done so before. The updater starts if the switch stands at on.
        case told
        /// The person turned the switch in Settings. Turned on, it starts the updater.
        case turned(isAutomatic: Bool)
        /// The person turned the same switch on the last screen of the first run. It is stored at once, as in Settings,
        /// and starts nothing: that is for `told`.
        case chosen(isAutomatic: Bool)
        /// The person pressed "Check now" in Settings.
        case pressedCheckNow
        /// The person asked for the window: "Update…", "Check for updates…", "Try again".
        case pressedUpdate
        /// The offer came before the person: it was drawn in the update window, or that window came to the front.
        case showedOffer(date: Date)
        /// The person pressed "Update and reopen", at that moment. The app has looked just now whether this account may
        /// replace it. A press that comes sooner than anyone can have read the offer is not taken.
        case agreed(mayReplace: Bool, date: Date)
        /// The person closed the window: "Not now", "Cancel", "Close", its close button or Escape.
        case closedWindow
        /// The person pressed "Open the download page".
        case pressedDownloadPage
        /// Sight is about to be removed: what is under way has to end, and nothing may begin.
        case stopped
        /// Sight stays after all, so updates go on as they were.
        case resumed
        /// The updater said something.
        case updater(Report)
    }

    /// Something the updater says. For each check: `began` if it is one of its own, `read` if it read a list of
    /// versions, one answer (`nothingNewer`, `outOfReach`, `found` or `failed`), and `ended`.
    enum Report: Sendable, Hashable {
        /// It began a check by itself.
        case began
        /// It has read a list of versions that it takes for ours, and what came of the check is still to come. `newest`
        /// is the newest release that the list names, whoever can have it, or `nil` where it names none. `isSigned` is
        /// `false` only for a list that is read without a signature (docs/engineering/updates.md §3.2).
        case read(newest: UpdateRelease?, isSigned: Bool)
        /// The list of versions has nothing newer.
        case nothingNewer(date: Date)
        /// The list of versions has a newer release, and it can't be installed on this Mac. There is nothing to answer.
        case outOfReach(UpdateRelease, UpdateObstacle, date: Date)
        /// The list of versions has a newer release. The updater waits to hear what to do with it.
        case found(UpdateOffer, date: Date)
        /// The check, the download or the installation went wrong. A download that was stopped is not a fault.
        case failed(UpdateFault)
        /// The update came further.
        case progressed(UpdateStage)
        /// The new version is unpacked. The updater waits to hear whether to install it.
        case ready
        /// It is done with this check or update, however it went, and can take the next.
        case ended
    }

    /// Something for the app to do.
    enum Step: Sendable, Hashable {
        /// Start the updater. With automatic checks on it asks at once if the last check is a day old. It is given at
        /// most once until a `stop`, and before any other step for the updater but `setAutomatic`.
        case start
        /// Let the updater go. It makes no check after this, a check it is at is given up with no answer and no
        /// `ended`, and nothing about it is saved. A later `start` begins anew.
        case stop
        /// Store whether the updater checks by itself. It can come before `start`.
        case setAutomatic(Bool)
        /// Ask the list of versions now.
        case check
        /// Leave the release that was found for later. The updater must find it again at the next check. It is never
        /// given for a release that is ready.
        case putOff
        /// Fetch the release that was found.
        case download
        /// Stop the download.
        case cancel
        /// Install the release that is ready, whether the updater just said so or found it ready, and open Sight again.
        case installAndReopen
        /// Give up the release that is ready, whether the updater just said so or found it ready, so that it is not
        /// installed when Sight quits either. The updater must find it again at the next check.
        case abandon
        /// Keep this answer for the next run of the app.
        case keep(UpdateAnswer)
        /// Open the update window, or bring it to the front.
        case showWindow
        /// Close the update window.
        case closeWindow
        /// Open the page that new versions are downloaded from.
        case openDownloadPage
        /// Have VoiceOver say what the row in Settings says now: the person asked there, and nothing moves the focus to
        /// the answer. It is the last step of the answer. It is given also while the window shows that answer, and not
        /// where the window asked last.
        case sayAnswer
    }
}
