// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightExplain
import Testing

/// What a person reads when an uninstall has ended or did not start, word for word, and what no ending may say.
struct UninstallNoticeTests {
    typealias Action = UninstallNotice.Action

    static let inTrash = "The app is in the Trash."
    static let stays = "The app stays where it is."
    static let couldNotMove = "The app couldn't be moved to the Trash, so please delete it yourself."
    static let settingsDeleted = "Its settings are deleted, and it no longer opens at login."
    static let deleted = "What it recorded for this account is deleted."
    static let kept = "What it recorded is still in your Library folder."
    static let couldNotDelete = "These couldn't be deleted:"
    static let loginItemIsOff = "Sight no longer opens at login. You can turn that on again in its settings."

    /// Every way an uninstall can finish, with nothing left, one thing left and everything left.
    static let finished: [UninstallEnding] = UninstallEnding.App.allCases.flatMap { app in
        UninstallEnding.Record.allCases.flatMap { record in
            ([[], Set(UninstallLeftover.allCases)] + UninstallLeftover.allCases.map { [$0] }).map {
                .finished(app: app, record: record, leftovers: $0)
            }
        }
    }

    static let stopped: [UninstallEnding] = [
        .updateUnderWay, .anotherCopyOpen, .earlierDeletionUnfinished, .recordNotOpen, .loginItemStillOn,
        .linkedRecordNotOpen(.folder), .linkedRecordNotOpen(.file), .recordIsLinked(.folder), .recordIsLinked(.file),
        .recordOutOfReach,
    ] + [false, true].flatMap { [
        .didNotStop(loginItemLeftOff: $0), .deletionStillOwed(loginItemLeftOff: $0),
        .anotherCopyOpened(loginItemLeftOff: $0), .recordLeft(loginItemLeftOff: $0),
    ] }

    static func words(_ notice: UninstallNotice) -> String {
        ([notice.title] + notice.lines + notice.paths + [notice.caption ?? ""] + notice.buttons.map(\.label))
            .joined(separator: "\n")
    }

    // MARK: - Nothing was removed

    /// An ending that leaves Sight running, and what a person reads for it.
    struct Refusal {
        let ending: UninstallEnding
        var title = "Nothing was removed"
        let line: String
        var buttons = [Action.ok]
    }

    static let refusals: [Refusal] = [
        Refusal(
            ending: .updateUnderWay, title: "Sight can't be uninstalled yet",
            line: "An update is being installed. Try again when it has finished."
        ),
        Refusal(
            ending: .anotherCopyOpen, title: "Sight can't be uninstalled yet",
            line: "Another copy of Sight is open. Quit it, then try again."
        ),
        Refusal(
            ending: .earlierDeletionUnfinished,
            line: "Sight couldn't finish deleting what you deleted earlier. Free some space and try again, or delete "
                + "the data too."
        ),
        Refusal(
            ending: .recordNotOpen,
            line: "Sight couldn't open its record, so it can't tell whether anything you deleted earlier is still in "
                + "it. Quit Sight, open it again and try once more, or delete the data too."
        ),
        // It does not offer to delete the data: that can't work then.
        Refusal(
            ending: .recordOutOfReach,
            line: "Sight's data can't be reached now. If it is on another disk, connect it, open Sight again and try "
                + "once more."
        ),
        Refusal(
            ending: .recordIsLinked(.folder),
            line: "Sight's data folder is a link to another place, and Sight doesn't delete through a link. Uninstall "
                + "and keep the data, then delete it yourself where the link leads."
        ),
        Refusal(
            ending: .recordIsLinked(.file),
            line: "A file in Sight's data folder is a link to another place, and Sight doesn't delete through a link. "
                + "Uninstall and keep the data, then delete it yourself, also where the link leads, with the files "
                + "beside it that begin with the same name."
        ),
        Refusal(
            ending: .loginItemStillOn,
            line: "Sight couldn't turn off opening at login. Turn it off in System Settings, then try again.",
            buttons: [.cancel, .openLoginItems]
        ),
    ]

    @Test(arguments: refusals)
    func `an uninstall that removed nothing says why and what to do`(_ refusal: Refusal) {
        let notice = UninstallNotice(refusal.ending)
        #expect(notice.title == refusal.title)
        #expect(notice.lines == [refusal.line])
        #expect(notice.buttons.map(\.action) == refusal.buttons)
        #expect(notice.paths.isEmpty)
        #expect(notice.caption == nil)
    }

    /// What the link leads to can be gone for good, and then only deleting the link helps. So its place is named.
    @Test(arguments: [
        (
            UninstallRecordLink.folder,
            "Sight's data folder is a link to another place, and Sight can't open what is there. If it is on another "
                + "disk, connect it, open Sight again and try once more. If it is gone for good, delete the link, then "
                + "try once more.",
            "This is the link:"
        ),
        (
            .file,
            "A file in Sight's data folder is a link to another place, and Sight can't open what is there. If it is on "
                + "another disk, connect it, open Sight again and try once more. If it is gone for good, delete the "
                + "link, then try once more.",
            "The link is in this folder:"
        ),
    ])
    func `where what a link leads to does not open, both ways on are said and the link's place is named`(
        link: UninstallRecordLink, reason: String, place: String
    ) {
        let notice = UninstallNotice(.linkedRecordNotOpen(link))
        #expect(notice.title == "Nothing was removed")
        #expect(notice.lines == [reason, place])
        #expect(notice.paths == ["~/Library/Application Support/\(SightProduct.appBundleIdentifier)"])
        #expect(notice.caption == nil)
        #expect(notice.buttons.map(\.action) == [.showInFinder, .ok])
    }

    /// Through a link Sight deletes nothing, and says to keep the data. So where that fails too, nothing sends the
    /// person back to deleting it: only the link is spoken of.
    @Test(arguments: UninstallRecordLink.allCases)
    func `of a record behind a link no notice sends the person round in a circle`(link: UninstallRecordLink) {
        let whenDeleting = Self.words(UninstallNotice(.recordIsLinked(link)))
        let whenKeeping = Self.words(UninstallNotice(.linkedRecordNotOpen(link)))
        #expect(whenDeleting.contains("Uninstall and keep the data"))
        #expect(!whenKeeping.localizedCaseInsensitiveContains("the data"))
        #expect(!whenKeeping.replacing("delete the link", with: "").localizedCaseInsensitiveContains("delete"))
    }

    @Test(arguments: [
        (UninstallEnding.didNotStop, "Sight couldn't close its record. Quit Sight, open it again, then try once more."),
        (
            UninstallEnding.deletionStillOwed,
            "Sight may still have something to clear from its record. Quit Sight, open it again, then try once more."
        ),
        (
            UninstallEnding.anotherCopyOpened,
            "Another copy of Sight was opened. Quit both, open Sight again, then try once more."
        ),
    ] as [(@Sendable (Bool) -> UninstallEnding, String)])
    func `an uninstall that stopped Sight and removed nothing only quits`(
        ending: @Sendable (Bool) -> UninstallEnding, reason: String
    ) {
        for loginItemLeftOff in [false, true] {
            let notice = UninstallNotice(ending(loginItemLeftOff))
            #expect(notice.title == "Nothing was removed")
            #expect(notice.lines == [reason] + (loginItemLeftOff ? [Self.loginItemIsOff] : []))
            #expect(notice.buttons.map(\.action) == [.quit])
            #expect(notice.paths.isEmpty)
            #expect(notice.caption == nil)
        }
    }

    @Test func `data that can't be deleted keeps the app, and the notice names the folder`() {
        let first = "Some of the data couldn't be deleted, so the app and its settings are still here."
        let last = "What is left is in this folder:"
        let notice = UninstallNotice(.recordLeft(loginItemLeftOff: false))
        #expect(notice.title == "Some of the data is left")
        #expect(notice.lines == [first, last])
        #expect(notice.paths == ["~/Library/Application Support/\(SightProduct.appBundleIdentifier)"])
        #expect(notice.buttons.map(\.action) == [.showInFinder, .quit])
        #expect(UninstallNotice(.recordLeft(loginItemLeftOff: true)).lines == [first, Self.loginItemIsOff, last])
    }

    // MARK: - The last window

    @Test(arguments: [
        (UninstallEnding.Record.deleted, deleted, [Action.done]),
        (
            .deletedButNotFolder,
            "What it recorded for this account is deleted. Its folder stays, because it holds files that Sight didn't "
                + "make. Finder may hide them.",
            [.showInFinder, .done]
        ),
        (.kept, kept, [.showInFinder, .done]),
    ])
    func `with the app in the Trash the last window says where the data is`(
        record: UninstallEnding.Record, line: String, buttons: [Action]
    ) {
        let notice = UninstallNotice(.finished(app: .inTrash, record: record, leftovers: []))
        #expect(notice.title == "\(SightProduct.name) is removed")
        #expect(notice.lines == [Self.inTrash, line])
        #expect(notice.paths.isEmpty)
        #expect(notice.caption == "System Settings may still list Sight for a while, under Menu Bar and Login Items & "
            + "Extensions. An app can't remove those lines.")
        #expect(notice.buttons.map(\.action) == buttons)
    }

    @Test(arguments: [
        (UninstallEnding.App.stays, "Sight's settings are removed", stays, [Action.quit]),
        (.couldNotMove, "The app is still here", couldNotMove, [.showInFinder, .quit]),
    ])
    func `where the app is still here the last window says so`(
        app: UninstallEnding.App, title: String, line: String, buttons: [Action]
    ) {
        let notice = UninstallNotice(.finished(app: app, record: .deleted, leftovers: []))
        #expect(notice.title == title)
        #expect(notice.lines == [line, Self.settingsDeleted, Self.deleted])
        #expect(notice.caption == nil)
        #expect(notice.buttons.map(\.action) == buttons)
    }

    @Test func `what could not be deleted is named by its place, always in the same order`() {
        let notice = UninstallNotice(.finished(app: .inTrash, record: .deleted, leftovers: [.settings, .caches]))
        let identifier = SightProduct.appBundleIdentifier
        #expect(notice.lines == [Self.inTrash, Self.deleted, Self.couldNotDelete])
        #expect(notice.paths == ["~/Library/Caches/\(identifier)", "~/Library/Preferences/\(identifier).plist"])
        #expect(notice.buttons.map(\.action) == [.showInFinder, .done])
    }

    @Test func `settings that could not be deleted are never said to be`() {
        let notice = UninstallNotice(.finished(app: .stays, record: .deleted, leftovers: [.settings]))
        #expect(notice.title == "The app is still here")
        #expect(notice.lines == [Self.stays, Self.deleted, Self.couldNotDelete])
    }

    // MARK: - What no ending may say

    @Test(arguments: stopped + finished)
    func `nothing is said to be gone that is not`(ending: UninstallEnding) {
        let words = Self.words(UninstallNotice(ending))
        guard case let .finished(app, record, leftovers) = ending else {
            for claim in ["is removed", "are removed", "is deleted", "are deleted", Self.inTrash] {
                #expect(!words.contains(claim))
            }
            return
        }
        #expect(words.contains(Self.inTrash) == (app == .inTrash))
        #expect(words.contains("\(SightProduct.name) is removed") == (app == .inTrash))
        #expect(words.contains(Self.deleted) == (record != .kept))
        #expect(words.contains(Self.kept) == (record == .kept))
        #expect(words.contains("settings are") == (app != .inTrash && !leftovers.contains(.settings)))
        for leftover in UninstallLeftover.allCases {
            #expect(words.contains("\n~/Library/\(leftover.pathInLibrary)\n") == leftovers.contains(leftover))
        }
        #expect(words.contains(Self.couldNotDelete) == !leftovers.isEmpty)
    }

    /// 1.0 has no extension and no helper, asks for no password, and never promises that nothing is left.
    @Test(arguments: stopped + finished)
    func `no ending overclaims or names a part that 1.0 does not have`(ending: UninstallEnding) {
        let words = Self.words(UninstallNotice(ending))
        for word in ["system extension", "network", "helper", "password", "complete", "trace", "everything"] {
            #expect(!words.localizedCaseInsensitiveContains(word))
        }
    }

    @Test(arguments: stopped + finished)
    func `only an ending after which Sight has stopped quits it`(ending: UninstallEnding) throws {
        let last = try #require(UninstallNotice(ending).buttons.last?.action)
        #expect([.quit, .done].contains(last) == ending.hasStopped)
    }

    @Test func `each button says what it does`() {
        let buttons = Set((Self.stopped + Self.finished).flatMap { UninstallNotice($0).buttons })
        let labels: [Action: String] = [
            .ok: "OK", .cancel: "Cancel", .openLoginItems: "Open Login Items", .showInFinder: "Show in Finder",
            .quit: "Quit", .done: "Done",
        ]
        #expect(buttons.count == Action.allCases.count)
        for button in buttons {
            #expect(button.label == labels[button.action])
        }
    }

    @Test func `what is under way is said without a promise of how long`() {
        #expect(UninstallProgress.allCases.map(\.text) == [
            "Canceling the update…",
            "Finishing what you deleted earlier. This can take a few minutes.",
        ])
    }
}
