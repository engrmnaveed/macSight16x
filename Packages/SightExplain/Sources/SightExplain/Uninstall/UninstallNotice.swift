// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// What a person reads when an uninstall has ended or did not start (M6-03).
///
/// It says that something is gone only where the ending says so, and names what could not be removed. Every word of it
/// is looked up as it is made, its buttons' too, so one made before the app is moved can be shown after: by then there
/// is no app left to look words up in.
public struct UninstallNotice: Sendable, Hashable {
    /// What the person may do next.
    public enum Action: Sendable, Hashable, CaseIterable {
        /// Closes the notice.
        case ok
        /// Closes the notice, where there is something else to do.
        case cancel
        /// Opens Login Items & Extensions in System Settings.
        case openLoginItems
        /// Shows what is left in Finder. What that is stands in the ending and not in `paths`, which do not name all of
        /// it: an app that could not be moved, the record where it or its folder stays, and each leftover.
        ///
        /// For a link that does not open it is the link itself, selected where it lies: opening it would lead to a
        /// place that is not there. The notice stays, since Sight goes on running.
        case showInFinder
        /// Quits Sight, which is still on this Mac.
        case quit
        /// Quits Sight, which is in the Trash.
        case done
    }

    /// A button of the notice.
    public struct Button: Sendable, Hashable {
        /// What it does.
        public let action: Action
        /// What it says.
        public let label: String

        fileprivate init(_ action: Action) {
            self.action = action
            label = switch action {
            case .ok: Words.ok
            case .cancel: Words.cancel
            case .openLoginItems: Words.openLoginItems
            case .showInFinder: Words.showInFinder
            case .quit: Words.quit
            case .done: Words.done
            }
        }
    }

    /// The folder of what Sight recorded, from the home folder.
    public static let recordFolder = "Library/Application Support/\(SightProduct.appBundleIdentifier)"

    /// How it ended, in a few words.
    public let title: String

    /// What was removed and what was not, a line each.
    public let lines: [String]

    /// The places that the last line speaks of, as a person reads them, with "~" for the home folder: not for opening.
    /// They are Sight's own names, never observed ones.
    public let paths: [String]

    /// What an app can't remove, or `nil` where there is nothing to say of it.
    public let caption: String?

    /// The buttons, the one that ends it last.
    public let buttons: [Button]

    /// Makes the notice for an ending.
    public init(_ ending: UninstallEnding) {
        switch ending {
        case .updateUnderWay:
            self.init(title: Words.notYet, lines: [Words.updateUnderWay], buttons: [.ok])
        case .anotherCopyOpen:
            self.init(title: Words.notYet, lines: [Words.anotherCopyOpen], buttons: [.ok])
        case .earlierDeletionUnfinished, .recordNotOpen, .recordOutOfReach, .recordIsLinked:
            self.init(title: Words.nothingRemoved, lines: Self.recordReason(ending), buttons: [.ok])
        case .linkedRecordNotOpen:
            self.init(
                title: Words.nothingRemoved,
                lines: Self.recordReason(ending),
                paths: ["~/\(Self.recordFolder)"],
                buttons: [.showInFinder, .ok]
            )
        case .loginItemStillOn:
            self.init(
                title: Words.nothingRemoved, lines: [Words.loginItemStillOn], buttons: [.cancel, .openLoginItems]
            )
        case let .didNotStop(loginItemLeftOff):
            self.init(stoppedWith: Words.didNotStop, loginItemLeftOff: loginItemLeftOff)
        case let .deletionStillOwed(loginItemLeftOff):
            self.init(stoppedWith: Words.deletionStillOwed, loginItemLeftOff: loginItemLeftOff)
        case let .anotherCopyOpened(loginItemLeftOff):
            self.init(stoppedWith: Words.anotherCopyOpened, loginItemLeftOff: loginItemLeftOff)
        case let .recordLeft(loginItemLeftOff):
            self.init(
                title: Words.recordLeftTitle,
                lines: [Words.recordLeft] + (loginItemLeftOff ? [Words.loginItemIsOff] : []) + [Words.recordLeftIn],
                paths: ["~/\(Self.recordFolder)"],
                buttons: [.showInFinder, .quit]
            )
        case let .finished(app, record, leftovers):
            self.init(app: app, record: record, leftovers: leftovers)
        }
    }

    /// Sight has stopped and nothing was removed, for one reason.
    private init(stoppedWith reason: String, loginItemLeftOff: Bool) {
        self.init(
            title: Words.nothingRemoved,
            lines: [reason] + (loginItemLeftOff ? [Words.loginItemIsOff] : []),
            buttons: [.quit]
        )
    }

    private init(app: UninstallEnding.App, record: UninstallEnding.Record, leftovers: Set<UninstallLeftover>) {
        // In the list's own order, so the same leftovers always read the same.
        let left = UninstallLeftover.allCases.filter(leftovers.contains)
        let settingsAreGone = !leftovers.contains(.settings)
        var lines = [Self.appLine(app)]
        // With the app in the Trash its settings go without saying; with the app still here they do not.
        if app != .inTrash, settingsAreGone {
            lines.append(Words.settingsDeleted)
        }
        lines.append(Self.recordLine(record))
        if !left.isEmpty {
            lines.append(Words.couldNotDelete)
        }
        let hasSomethingToShow = app == .couldNotMove || record != .deleted || !left.isEmpty
        self.init(
            title: Self.title(app, settingsAreGone: settingsAreGone),
            lines: lines,
            paths: left.map { "~/Library/\($0.pathInLibrary)" },
            caption: app == .inTrash ? Words.systemSettings : nil,
            buttons: (hasSomethingToShow ? [.showInFinder] : []) + [app == .inTrash ? .done : .quit]
        )
    }

    private init(
        title: String,
        lines: [String],
        paths: [String] = [],
        caption: String? = nil,
        buttons: [Action]
    ) {
        self.title = title
        self.lines = lines
        self.paths = paths
        self.caption = caption
        self.buttons = buttons.map(Button.init)
    }

    private static func title(_ app: UninstallEnding.App, settingsAreGone: Bool) -> String {
        switch app {
        case .inTrash: Words.removed
        case .stays where settingsAreGone: Words.settingsRemoved
        case .stays, .couldNotMove: Words.appIsStillHere
        }
    }

    /// What about the record kept anything from being removed while Sight goes on running.
    private static func recordReason(_ ending: UninstallEnding) -> [String] {
        switch ending {
        case .earlierDeletionUnfinished: [Words.earlierDeletionUnfinished]
        case .recordNotOpen: [Words.recordNotOpen]
        case .linkedRecordNotOpen(.folder): [Words.linkedFolderNotOpen, Words.thisIsTheLink]
        case .linkedRecordNotOpen(.file): [Words.linkedFileNotOpen, Words.linkIsIn]
        case .recordOutOfReach: [Words.recordOutOfReach]
        case .recordIsLinked(.folder): [Words.folderIsLinked]
        case .recordIsLinked(.file): [Words.fileIsLinked]
        default: []
        }
    }

    private static func appLine(_ app: UninstallEnding.App) -> String {
        switch app {
        case .inTrash: Words.appInTrash
        case .stays: Words.appStays
        case .couldNotMove: Words.appCouldNotMove
        }
    }

    private static func recordLine(_ record: UninstallEnding.Record) -> String {
        switch record {
        case .deleted: Words.recordDeleted
        case .deletedButNotFolder: Words.recordDeletedButNotFolder
        case .kept: Words.recordKept
        }
    }
}

/// The notice's words.
private enum Words {
    // MARK: Titles

    static let notYet = String(
        localized: "Sight can't be uninstalled yet",
        comment: "Title when an uninstall can't start: an update is under way, or a second copy of the app is open."
    )
    static let nothingRemoved = String(
        localized: "Nothing was removed",
        comment: "Title when an uninstall stopped before it removed anything."
    )
    static let recordLeftTitle = String(
        localized: "Some of the data is left",
        comment: "Title when an uninstall could not delete all the app recorded, and stopped there."
    )
    static let removed = String(
        localized: "\(SightProduct.name) is removed",
        comment: "Title of the last window after an uninstall. The argument is the product name."
    )
    static let settingsRemoved = String(
        localized: "Sight's settings are removed",
        comment: "Title of the last window where the app itself stays and its settings were removed."
    )
    static let appIsStillHere = String(
        localized: "The app is still here",
        comment: "Title of the last window where the app itself could not be removed."
    )

    // MARK: Nothing removed

    static let updateUnderWay = String(
        localized: "An update is being installed. Try again when it has finished.",
        comment: "Why an uninstall can't start: an app update can't be cancelled any more."
    )
    static let anotherCopyOpen = String(
        localized: "Another copy of Sight is open. Quit it, then try again.",
        comment: "Why an uninstall can't start: a second copy of the app is running."
    )
    static let earlierDeletionUnfinished = String(
        localized: """
        Sight couldn't finish deleting what you deleted earlier. Free some space and try again, or delete the data too.
        """,
        comment: "Why an uninstall that keeps the data stopped: data deleted before is not cleared from the file yet."
    )
    static let recordNotOpen = String(
        localized: """
        Sight couldn't open its record, so it can't tell whether anything you deleted earlier is still in it. Quit \
        Sight, open it again and try once more, or delete the data too.
        """,
        comment: "Why an uninstall that keeps the data stopped: the app's database did not open."
    )
    static let linkedFolderNotOpen = String(
        localized: """
        Sight's data folder is a link to another place, and Sight can't open what is there. If it is on another disk, \
        connect it, open Sight again and try once more. If it is gone for good, delete the link, then try once more.
        """,
        comment: """
        Why an uninstall that keeps the data stopped: the app's data folder is a symbolic link, and the database there \
        did not open.
        """
    )
    static let linkedFileNotOpen = String(
        localized: """
        A file in Sight's data folder is a link to another place, and Sight can't open what is there. If it is on \
        another disk, connect it, open Sight again and try once more. If it is gone for good, delete the link, then \
        try once more.
        """,
        comment: """
        Why an uninstall that keeps the data stopped: a file of the app's database is a symbolic link, and the \
        database did not open.
        """
    )
    static let thisIsTheLink = String(
        localized: "This is the link:",
        comment: "After why an uninstall stopped: the app's data folder is a symbolic link. Its path follows."
    )
    static let linkIsIn = String(
        localized: "The link is in this folder:",
        comment: "After why an uninstall stopped: a file of the database is a link. Its folder's path follows."
    )
    static let recordOutOfReach = String(
        localized: """
        Sight's data can't be reached now. If it is on another disk, connect it, open Sight again and try once more.
        """,
        comment: "Why an uninstall stopped, keeping or deleting the data: the folder above its folder can't be opened."
    )
    static let folderIsLinked = String(
        localized: """
        Sight's data folder is a link to another place, and Sight doesn't delete through a link. Uninstall and keep \
        the data, then delete it yourself where the link leads.
        """,
        comment: "Why an uninstall that deletes the data stopped: the app's data folder is a symbolic link."
    )
    static let fileIsLinked = String(
        localized: """
        A file in Sight's data folder is a link to another place, and Sight doesn't delete through a link. Uninstall \
        and keep the data, then delete it yourself, also where the link leads, with the files beside it that begin \
        with the same name.
        """,
        comment: "Why an uninstall that deletes the data stopped: a file of the app's database is a symbolic link."
    )
    static let loginItemStillOn = String(
        localized: "Sight couldn't turn off opening at login. Turn it off in System Settings, then try again.",
        comment: "Why an uninstall stopped: the app is still among the login items."
    )
    static let didNotStop = String(
        localized: "Sight couldn't close its record. Quit Sight, open it again, then try once more.",
        comment: "Why an uninstall stopped: the app's database did not close in time."
    )
    static let deletionStillOwed = String(
        localized: """
        Sight may still have something to clear from its record. Quit Sight, open it again, then try once more.
        """,
        comment: "Why an uninstall that keeps the data stopped: something in it may go only when the app next starts."
    )
    static let anotherCopyOpened = String(
        localized: "Another copy of Sight was opened. Quit both, open Sight again, then try once more.",
        comment: "Why an uninstall stopped: a second copy of the app was started while this one was closing."
    )
    static let loginItemIsOff = String(
        localized: "Sight no longer opens at login. You can turn that on again in its settings.",
        comment: "After an uninstall that stopped: opening at login was turned off, and still is."
    )

    // MARK: Removed, or not all of it

    static let recordLeft = String(
        localized: "Some of the data couldn't be deleted, so the app and its settings are still here.",
        comment: "An uninstall could not delete all the app recorded, and stopped there."
    )
    static let recordLeftIn = String(
        localized: "What is left is in this folder:",
        comment: "An uninstall could not delete all the app recorded. The folder's path follows."
    )
    static let appInTrash = String(
        localized: "The app is in the Trash.",
        comment: "Last window after an uninstall: where the app is."
    )
    static let appStays = String(
        localized: "The app stays where it is.",
        comment: "Last window where the app could not be moved, as the question had said."
    )
    static let appCouldNotMove = String(
        localized: "The app couldn't be moved to the Trash, so please delete it yourself.",
        comment: "Last window after an uninstall in which only the app itself could not be removed."
    )
    static let settingsDeleted = String(
        localized: "Its settings are deleted, and it no longer opens at login.",
        comment: "Last window where the app stays: what happened to its settings and its login item."
    )
    static let recordDeleted = String(
        localized: "What it recorded for this account is deleted.",
        comment: "Last window after an uninstall that deleted what the app recorded."
    )
    static let recordDeletedButNotFolder = String(
        localized: """
        What it recorded for this account is deleted. Its folder stays, because it holds files that Sight didn't \
        make. Finder may hide them.
        """,
        comment: "Last window after an uninstall: the app's data folder holds others' files, perhaps only hidden ones."
    )
    static let recordKept = String(
        localized: "What it recorded is still in your Library folder.",
        comment: "Last window after an uninstall that kept what the app recorded."
    )
    static let couldNotDelete = String(
        localized: "These couldn't be deleted:",
        comment: "Last window after an uninstall. The paths of small files that are left follow, a line each."
    )
    static let systemSettings = String(
        localized: """
        System Settings may still list Sight for a while, under Menu Bar and Login Items & Extensions. An app can't \
        remove those lines.
        """,
        comment: "Caption of the last window after an uninstall. The two names are those of System Settings' pages."
    )

    // MARK: Buttons

    static let ok = String(
        localized: "OK",
        comment: "Button that closes the notice of an uninstall that did not start."
    )
    static let cancel = String(
        localized: "Cancel",
        comment: "Button that closes the notice of an uninstall that stopped at the login item."
    )
    static let openLoginItems = String(
        localized: "Open Login Items",
        comment: "Button that opens Login Items & Extensions in System Settings."
    )
    static let showInFinder = String(
        localized: "Show in Finder",
        comment: "Button that shows in Finder what an uninstall left, or the link that kept it from starting."
    )
    static let quit = String(
        localized: "Quit",
        comment: "Button of the last window that quits the app, which is still on this Mac."
    )
    static let done = String(
        localized: "Done",
        comment: "Button of the last window that quits the app, which is in the Trash."
    )
}
