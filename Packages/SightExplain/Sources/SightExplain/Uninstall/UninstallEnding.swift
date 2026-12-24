// SPDX-License-Identifier: Apache-2.0

/// How an uninstall ended, or why it did not start (M6-03): what `UninstallNotice` words.
///
/// The first eight leave Sight running and nothing removed. After the others Sight has stopped and only quits.
public enum UninstallEnding: Sendable, Hashable {
    /// An update is at a point where it can't be cancelled.
    case updateUnderWay
    /// A second copy of Sight is open, which would go on writing.
    case anotherCopyOpen
    /// The data was to be kept, and a deletion the person asked for earlier could not be finished in it.
    case earlierDeletionUnfinished
    /// The data was to be kept, and Sight could not open it, so it can't tell whether something the person deleted
    /// earlier is still in it.
    case recordNotOpen
    /// The same, where the data lies behind a link: what it leads to may be on a disk that is away, or gone for good.
    /// It has its own words, since those for `recordNotOpen` say to delete the data instead, and Sight does not do that
    /// while the link is there.
    case linkedRecordNotOpen(UninstallRecordLink)
    /// Not even the folder that the data folder lies in can be looked into, as with its disk away. The data was to be
    /// deleted, or it was to be kept and had not opened. Deleting it can't work then, so the words don't offer that.
    case recordOutOfReach
    /// The data was to be deleted, and it lies behind a link, through which Sight deletes nothing.
    case recordIsLinked(UninstallRecordLink)
    /// Opening at login could not be turned off.
    case loginItemStillOn
    /// Sight did not stop in time, so nothing was removed. `loginItemLeftOff` when opening at login had been on and
    /// could not be turned on again.
    case didNotStop(loginItemLeftOff: Bool)
    /// The data was to be kept, and as Sight stopped, something in it was still to be cleared. Nothing was removed, and
    /// the next start clears it. `loginItemLeftOff` as above.
    case deletionStillOwed(loginItemLeftOff: Bool)
    /// A second copy of Sight was opened while this one stopped. Nothing was removed. `loginItemLeftOff` as above.
    case anotherCopyOpened(loginItemLeftOff: Bool)
    /// Some of what Sight recorded could not be deleted, so the app and its settings stay. `loginItemLeftOff` when
    /// opening at login had been on: the uninstall had turned it off by then.
    case recordLeft(loginItemLeftOff: Bool)
    /// Everything that could be removed is.
    case finished(app: App, record: Record, leftovers: Set<UninstallLeftover>)

    /// Where the app is after an uninstall that finished.
    public enum App: Sendable, Hashable, CaseIterable {
        /// In the Trash.
        case inTrash
        /// Where it was, as the question said it would be.
        case stays
        /// Where it was, although it was to be moved.
        case couldNotMove
    }

    /// Where what Sight recorded is after an uninstall that finished.
    public enum Record: Sendable, Hashable, CaseIterable {
        /// Deleted, with its folder, or with nothing left in it where the folder itself could not be removed.
        case deleted
        /// Deleted. Its folder stays, for it holds files that Sight did not make.
        case deletedButNotFolder
        /// Kept, as the person chose.
        case kept
    }

    /// Whether Sight has stopped, so that all it can still do is quit.
    public var hasStopped: Bool {
        switch self {
        case .updateUnderWay, .anotherCopyOpen, .earlierDeletionUnfinished, .recordNotOpen, .linkedRecordNotOpen,
             .recordOutOfReach, .recordIsLinked, .loginItemStillOn: false
        case .didNotStop, .deletionStillOwed, .anotherCopyOpened, .recordLeft, .finished: true
        }
    }
}
