// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightExplain

/// Everything an uninstall looks at and does to this Mac, a call each (M6-03).
///
/// `Uninstaller` holds the order and what a failure means; this does the acts and says how each went. The app has the
/// one real implementation. Every test has a stand-in, because the real ones would use this Mac's own Trash, login
/// items and settings, and demo mode is never given any.
///
/// Every place is this app's own, by its fixed name (`UninstallLeftover`, the store's own list). A link is removed as
/// a link and never followed, and nothing asks for a password.
@MainActor
public protocol UninstallParts: AnyObject {
    // MARK: Looking, which changes nothing

    /// Where the app's own update stands.
    func updateStage() -> UninstallUpdateStage

    /// Whether a second copy of Sight is open in this account.
    func isAnotherCopyOpen() -> Bool

    /// Whether the app can be moved to the Trash.
    func app() async -> UninstallApp

    /// Whether the store still has to clear something the person deleted from its file. Unknown when the store did not
    /// open.
    func isEarlierDeletionOwed() async -> Observed<Bool>

    // MARK: Before anything is removed

    /// Ends what an update has under way and starts no new check, and says whether nothing is under way any more.
    ///
    /// A download is cancelled. Unpacking can't be, so it is waited for, no longer than `limit`. An update that is
    /// ready is answered so that it is **not** installed: one that is only put off is installed when the app quits, and
    /// Sight would be back. It ends soon after its task is cancelled.
    func stopUpdates(within limit: Duration) async -> Bool

    /// Lets updates be checked for again, since Sight stays. It does nothing where they were never stopped.
    func resumeUpdates()

    /// Clears from the file what the person deleted earlier, and says whether it is done. It ends soon after its task
    /// is cancelled, and what is left is still owed.
    func finishEarlierDeletion() async -> Bool

    /// Takes Sight off the login items. Not being among them is no failure.
    func turnOffLoginItem() async -> UninstallLoginItem

    /// Puts Sight back among the login items, and says whether it is.
    func turnOnLoginItem() async -> Bool

    /// Closes every window and the menu bar item, stops every reader and closes the store, and says whether all of it
    /// ended within `limit`. Nothing of Sight writes to its files or its settings after this.
    func stopEverything(within limit: Duration) async -> Bool

    // MARK: Removing

    /// Deletes what Sight recorded, its database first, and says whether every file of it is seen to be gone.
    func deleteRecord() async -> UninstallRecordDeletion

    /// Deletes what macOS and the updater keep for Sight, and gives back what is still there.
    func deleteCaches() async -> Set<UninstallLeftover>

    /// Clears the settings and deletes their file, and says whether both are gone.
    func deleteSettings() async -> Bool

    /// Makes the last window whole, with either of its two texts, so that showing it needs nothing from the app's own
    /// folder, which is about to move. It writes no setting, since they are gone by now.
    func prepareLastWindow(moved: UninstallNotice, notMoved: UninstallNotice)

    /// Moves the app to the Trash, and says whether it is there.
    func moveAppToTrash() async -> Bool
}

/// Where an update of the app stands, as far as an uninstall needs to know.
public enum UninstallUpdateStage: Sendable, Hashable, CaseIterable {
    /// Nothing is under way.
    case nothing
    /// It can still be cancelled, or will be soon.
    case canBeCancelled
    /// It is being installed and can't be cancelled.
    case beingInstalled
}

/// What taking Sight off the login items came to.
public enum UninstallLoginItem: Sendable, Hashable, CaseIterable {
    /// It was on, and is off.
    case turnedOff
    /// It was not on.
    case wasOff
    /// It is still on.
    case stillOn
}

/// What deleting Sight's record came to.
public enum UninstallRecordDeletion: Sendable, Hashable, CaseIterable {
    /// Every file is gone, and so is their folder.
    case deleted
    /// Every file is gone. The folder holds files that Sight did not make, and stays.
    case deletedButNotFolder
    /// Something of it is still there.
    case failed
}
