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
///
/// **What a call's comment demands, `Uninstaller` and its words rely on and can't check.** Each demand is one that the
/// tests of the real part hold, on files and services of their own.
@MainActor
public protocol UninstallParts: AnyObject {
    // MARK: Looking, which changes nothing

    /// Where the app's own update stands.
    func updateStage() -> UninstallUpdateStage

    /// Whether a second copy of Sight is open in this account.
    func isAnotherCopyOpen() -> Bool

    /// What of Sight's record is a link to another place, or `nil` where nothing is. The store works through one, so
    /// the record then lies where it leads, and Sight does not delete it from there.
    ///
    /// It is asked while Sight runs, and opens no file of the record: closing one again would take SQLite's locks away.
    /// It answers too where the store did not open, and where a link leads to nothing.
    func recordLink() -> UninstallRecordLink?

    /// Whether the folder that the record's folder lies in can be looked into now. Where it can't, as with its disk
    /// away, nothing of the record can be opened, seen or deleted, and `recordLink()` finds nothing.
    ///
    /// It says how things are as it is asked, and nothing of whether the store is open.
    func isRecordWithinReach() -> Bool

    /// Whether the app can be moved to the Trash.
    func app() async -> UninstallApp

    /// Whether something the person deleted still has to be cleared from the store's file.
    ///
    /// - It counts every such debt: a rebuild that is marked as owed, the clean-up of answers, which has a mark of its
    ///   own, and a clearing after a change to the list of browsers. **That last one has no mark in the file**, so it
    ///   is asked of the running store.
    /// - What went only because of its age does not count: the person deleted nothing.
    /// - **Unknown means that the store did not open, never that it is still opening.** An opening under way is waited
    ///   for, and so is an erase that was asked for. The words for unknown say to open Sight again, which would be no
    ///   help to somebody whose large record is only slow to open.
    func isEarlierDeletionOwed() async -> Observed<Bool>

    // MARK: Before anything is removed

    /// Ends what an update has under way and starts no new check, and says whether nothing is under way any more.
    ///
    /// - A download is cancelled. Unpacking can't be, so it is waited for, no longer than `limit`.
    /// - An update that is ready is answered so that it is **not** installed: one that is only put off is installed
    ///   when the app quits, and Sight would be back.
    /// - **It saves nothing that the next start reads:** not that checks are off, and no version to skip. An uninstall
    ///   can stop, or Sight can end, with `resumeUpdates()` never called. So an update that is only offered is put off,
    ///   and "skip" is the answer only to one that is ready, where the updater does not remember it.
    /// - It ends soon after its task is cancelled.
    func stopUpdates(within limit: Duration) async -> Bool

    /// Lets updates be checked for again, since Sight stays. It does nothing where they were never stopped.
    func resumeUpdates()

    /// Clears from the file what the person deleted earlier, and says whether it is done: every debt that
    /// `isEarlierDeletionOwed()` counts.
    ///
    /// It ends soon after its task is cancelled, and what is left is still owed. A rebuild of the store runs to its end
    /// whoever waits for it, so this part gives the rebuild up, or stops waiting for it and answers `false`.
    func finishEarlierDeletion() async -> Bool

    /// Takes Sight off the login items. Not being among them is no failure.
    ///
    /// - It asks macOS to take Sight off whatever a switch in Sight reads. One that the person turned off in System
    ///   Settings reads as off while Sight is still on macOS's list, and would stay there after the uninstall. So this
    ///   calls the service and not the model of the Settings row, which does nothing where the switch is off already.
    /// - Such a one is answered `.wasOff`, so that nothing turns it on again later.
    /// - The answer is what macOS says afterwards, never whether the call threw. An unfamiliar answer then stops
    ///   the uninstall as `.stillOn`. An unfamiliar first answer alone gives no reason to turn the item back on.
    func turnOffLoginItem() async -> UninstallLoginItem

    /// Puts Sight back among the login items, and says whether it is, by what macOS says afterwards.
    func turnOnLoginItem() async -> Bool

    /// Closes every window and the menu bar item, stops every reader and closes the store, and says how that ended.
    ///
    /// - The last batch is written as Sight stops, and can itself bring something to clear. For a record that is kept
    ///   the stop tries once to clear it, which a quit leaves to the next start: after an uninstall there may be none.
    ///   It answers `.stoppedStillOwing` unless it **knows** that nothing is owed. It counts what
    ///   `isEarlierDeletionOwed()` counts. For a record that goes it gives a rebuild up, and what is owed does not
    ///   matter.
    /// - The store is closed only when it is seen to have closed. An error in closing it is `.notStopped`.
    /// - Nothing of Sight writes to its files or its settings after this, the last window among them, also where the
    ///   app stays. A quit after it does not run the ordinary stop again, which would save settings that are gone.
    func stopEverything(keepsRecord: Bool, within limit: Duration) async -> UninstallStop

    // MARK: Removing

    /// Deletes what Sight recorded, its database first, and says whether every file of it is seen to be gone.
    ///
    /// - **Where the data folder or a file of the record is a link, the answer is `.failed` and never "deleted".** The
    ///   store works through a link, so removing it would leave the data where it leads. The link is looked for before
    ///   the first file is deleted, so nothing is. It is seen here only if it was made after `recordLink()` was asked.
    /// - A folder that is empty and can't be removed is `.deleted`: it holds no file, so `.deletedButNotFolder` would
    ///   be false.
    func deleteRecord() async -> UninstallRecordDeletion

    /// Deletes what macOS and the updater keep for Sight, and gives back what is still there.
    func deleteCaches() async -> Set<UninstallLeftover>

    /// Clears the settings and deletes their file, and says whether both are gone. Nothing writes one after it.
    func deleteSettings() async -> Bool

    /// Makes the last window whole, with either of its two texts, so that showing it needs nothing from the app's own
    /// folder, which is about to move. It writes no setting, since they are gone by now.
    func prepareLastWindow(moved: UninstallNotice, notMoved: UninstallNotice)

    /// Moves the app to the Trash, and says whether it is there. It first looks that what lies at the path is still
    /// this app, and moves nothing else.
    func moveAppToTrash() async -> Bool
}

/// What stopping Sight came to.
public enum UninstallStop: Sendable, Hashable, CaseIterable {
    /// Everything has stopped, and the store is closed.
    case stopped
    /// Everything has stopped, and the store's file may still hold something the person deleted. The next start clears
    /// it.
    case stoppedStillOwing
    /// Something did not stop in time, or was not seen to.
    case notStopped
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
    /// It was not on, or the person had turned it off in System Settings.
    case wasOff
    /// It is off now. Its earlier state was unknown, so there is nothing to restore.
    case wasUnknown
    /// It is still on, or the new reading is unknown.
    case stillOn
}

/// What deleting Sight's record came to.
public enum UninstallRecordDeletion: Sendable, Hashable, CaseIterable {
    /// Every file is gone, and so is their folder, or nothing is left in it.
    case deleted
    /// Every file is gone. The folder holds files that Sight did not make, and stays.
    case deletedButNotFolder
    /// Something of it is still there.
    case failed
}
