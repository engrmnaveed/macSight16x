// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
@testable import SightPresentation
import Testing

/// What the update window says at each point of an update.
@Suite(.hangCeiling)
struct UpdateWindowContentTests {
    private typealias Fixture = UpdateFixtures

    private static let toOffer: [UpdateModel.Event] = [
        .launched, .pressedUpdate, .found(Fixture.offer, date: Fixture.now),
    ]
    private static let toDownload = toOffer + [.readOffer, .agreed(mayReplace: true)]

    private func content(
        _ events: [UpdateModel.Event],
        in start: UpdateModel = Fixture.model()
    ) -> UpdateWindowContent? {
        Fixture.run(events, in: start).model.windowContent(now: Fixture.now, formatter: Fixture.formatter)
    }

    @Test func `no window, no content`() {
        #expect(content([.launched, .began]) == nil)
    }

    @Test func `while it asks`() {
        #expect(content([.launched, .pressedUpdate]) == UpdateWindowContent(
            headline: "Checking for a newer version…", progress: .unknown, actions: [.cancel]
        ))
    }

    /// Only whether Return presses the button changes once the offer can have been read.
    @Test(arguments: [([], false), ([.sawOffer], false), ([.readOffer], true)] as [([UpdateModel.Event], Bool)])
    func `with a newer version`(shown: [UpdateModel.Event], isArmed: Bool) {
        #expect(content(Self.toOffer + shown) == UpdateWindowContent(
            headline: "Version 1.0.1 is available.", detail: "You have version 1.0.0.", notes: Fixture.notes,
            explanation: "Sight downloads it, then closes and opens again.", actions: [.updateAndReopen, .notNow],
            isArmed: isArmed
        ))
    }

    @Test func `an offer with no readable notes has no heading for them`() {
        let bare = UpdateOffer(release: Fixture.next, notes: UpdateNotes(ObservedString(" \n\u{200B}")))
        let shown = content([.launched, .pressedUpdate, .found(bare, date: Fixture.now)])
        #expect(shown?.headline == "Version 1.0.1 is available.")
        #expect(shown?.notes == nil)
    }

    /// Both numbers come from the network, so a whole that cannot be is not shown and makes no share.
    @Test(arguments: [
        Download(0, of: nil, detail: nil, progress: .unknown),
        Download(0, of: 12_000_000, detail: nil, progress: .share(0)),
        Download(3_000_000, of: 12_000_000, detail: "3.0 MB of 12 MB", progress: .share(0.25)),
        Download(12_000_000, of: 12_000_000, detail: "12 MB of 12 MB", progress: .share(1)),
        Download(3_000_000, of: nil, detail: "3.0 MB", progress: .unknown),
        Download(3_000_000, of: 0, detail: "3.0 MB", progress: .unknown),
        Download(3_000_000, of: -1, detail: "3.0 MB", progress: .unknown),
        Download(3_000_000, of: 2_000_000, detail: "3.0 MB", progress: .unknown),
        Download(-3, of: 12, detail: nil, progress: .unknown),
    ])
    func `while it downloads`(download: Download) {
        #expect(content(Self.toDownload + [.progressed(download.stage)]) == UpdateWindowContent(
            headline: "Downloading version 1.0.1.", detail: download.detail, progress: download.progress,
            actions: [.cancel]
        ))
    }

    /// How far a download is, and what the window says of it.
    struct Download: Sendable {
        let stage: UpdateStage
        let detail: String?
        let progress: UpdateWindowContent.Progress

        init(_ received: Int64, of expected: Int64?, detail: String?, progress: UpdateWindowContent.Progress) {
            stage = .downloading(received: received, expected: expected)
            self.detail = detail
            self.progress = progress
        }
    }

    /// Nothing can be stopped any more, so nothing offers to.
    @Test func `while it unpacks and installs`() {
        #expect(content(Self.toDownload + [.progressed(.unpacking)]) == UpdateWindowContent(
            headline: "Unpacking version 1.0.1.", progress: .unknown, actions: []
        ))
        #expect(content(Self.toDownload + [.progressed(.unpacking), .ready]) == UpdateWindowContent(
            headline: "Installing version 1.0.1. Sight closes and opens again.", progress: .unknown, actions: []
        ))
    }

    @Test func `with nothing newer`() {
        #expect(content([.launched, .pressedUpdate, .nothingNewer(date: Fixture.now)]) == UpdateWindowContent(
            headline: "No newer version was found.", detail: "Version 1.0.0. Last checked today at 10:02.",
            actions: [.close]
        ))
    }

    /// For the same two days, and there is nothing to install.
    @Test(arguments: [
        (0.0, "Version 1.0.1 needs macOS 27 or later.", "Version 1.0.0. Last checked today at 10:02."),
        (48.1, "Last checked Mar 10 at 09:56.", "Version 1.0.0."),
    ])
    func `with a newer version that this Mac can't take`(hoursAgo: Double, headline: String, detail: String) {
        let date = Fixture.now.addingTimeInterval(-hoursAgo * 3600)
        let events: [UpdateModel.Event] = [
            .launched, .pressedUpdate, .outOfReach(Fixture.next, Fixture.obstacle, date: date), .ended,
        ]
        #expect(content(events) == UpdateWindowContent(headline: headline, detail: detail, actions: [.close]))
    }

    /// Nobody knows why, so nothing says that it can't run here: the page has it for whoever wants to try.
    @Test func `with a newer version that was not offered it opens the download page`() {
        let events: [UpdateModel.Event] = [
            .launched, .pressedUpdate, .outOfReach(Fixture.next, .notSaid, date: Fixture.now), .ended,
        ]
        #expect(content(events) == UpdateWindowContent(
            headline: "Version 1.0.1 is available, but Sight can't install it by itself.",
            detail: "Version 1.0.0. Last checked today at 10:02.", actions: [.openDownloadPage, .close]
        ))
    }

    /// The updater and this Mac do not agree on what stands in the way. The window then says neither, as the row does.
    @Test func `what this Mac has already is not named as missing`() {
        let events: [UpdateModel.Event] = [
            .launched, .pressedUpdate, .outOfReach(Fixture.next, Fixture.obstacle, date: Fixture.now), .ended,
        ]
        let newer = Fixture.model(Fixture.setup(macOS: Fixture.system("27.0.0")))
        #expect(content(events, in: newer) == UpdateWindowContent(
            headline: "Last checked today at 10:02.", detail: "Version 1.0.0.", actions: [.close]
        ))
    }

    /// The same two days as the row in Settings. After them the window only says when the answer came.
    @Test(arguments: [
        (48.0, "No newer version was found.", "Version 1.0.0. Last checked Mar 10 at 10:02."),
        (48.1, "Last checked Mar 10 at 09:56.", "Version 1.0.0."),
        (720.0, "Last checked Feb 10 at 10:02.", "Version 1.0.0."),
        (-3.0, "Last checked today at 13:02.", "Version 1.0.0."),
    ])
    func `a window left open says for two days that nothing newer was found`(
        hoursAgo: Double, headline: String, detail: String
    ) {
        let date = Fixture.now.addingTimeInterval(-hoursAgo * 3600)
        #expect(content([.launched, .pressedUpdate, .nothingNewer(date: date), .ended]) == UpdateWindowContent(
            headline: headline, detail: detail, actions: [.close]
        ))
    }

    /// The next daily check can fail too. Settings says so, and so does the window.
    @Test(arguments: [
        (UpdateFault.noAnswer, "Couldn't check."),
        (.listNotSigned, "The list of versions didn't carry Sight's signature, so it wasn't used."),
    ])
    func `a window left open tells of a daily check that failed`(fault: UpdateFault, headline: String) {
        let left = content([
            .launched, .pressedUpdate, .nothingNewer(date: Fixture.yesterday), .ended, .began, .failed(fault), .ended,
        ])
        #expect(left == UpdateWindowContent(
            headline: headline, detail: "Last checked yesterday at 09:02.", actions: [.tryAgain, .close]
        ))
    }

    /// The row in Settings goes on naming the version that is known, and so does the window.
    @Test(arguments: [
        (UpdateFault.noAnswer, "Couldn't check."),
        (.listNotSigned, "The list of versions didn't carry Sight's signature, so it wasn't used."),
    ])
    func `with a newer version known, a check that failed names it`(fault: UpdateFault, headline: String) {
        let known = Fixture.model(answer: UpdateAnswer(date: Fixture.yesterday, newest: Fixture.next))
        #expect(content([.launched, .pressedUpdate, .failed(fault)], in: known) == UpdateWindowContent(
            headline: headline, detail: "Version 1.0.1 is available. Last checked yesterday at 09:02.",
            actions: [.tryAgain, .close]
        ))
    }

    /// One that this Mac can't take is known all the same, for the two days that the row says so.
    @Test(arguments: [
        (UpdateFault.noAnswer, "Couldn't check."),
        (.listNotSigned, "The list of versions didn't carry Sight's signature, so it wasn't used."),
    ])
    func `with a newer version out of reach, a check that failed names it`(fault: UpdateFault, headline: String) {
        func content(hoursAgo: Double, on macOS: UpdateMacOS = Fixture.macOS) -> UpdateWindowContent? {
            let date = Fixture.now.addingTimeInterval(-hoursAgo * 3600)
            let known = Fixture.model(Fixture.setup(macOS: macOS), answer: Fixture.outOfReach(date: date))
            return self.content([.launched, .pressedUpdate, .failed(fault)], in: known)
        }
        #expect(content(hoursAgo: 25) == UpdateWindowContent(
            headline: headline, detail: "Version 1.0.1 needs macOS 27 or later. Last checked yesterday at 09:02.",
            actions: [.tryAgain, .close]
        ))
        #expect(content(hoursAgo: 48.1)?.detail == "Last checked Mar 10 at 09:56.")
        // The person has that macOS by now.
        #expect(content(hoursAgo: 25, on: Fixture.system("27.0.0"))?.detail == "Last checked yesterday at 09:02.")
    }

    @Test func `a window left open tells of the next day's find`() {
        let left = content([
            .launched, .pressedUpdate, .nothingNewer(date: Fixture.yesterday), .ended, .began,
            .found(Fixture.offer, date: Fixture.now), .ended,
        ])
        #expect(left == UpdateWindowContent(
            headline: "Version 1.0.1 is available.", detail: "You have version 1.0.0.", actions: [.update, .close]
        ))
    }

    @Test func `with no answer it says when the last one came`() {
        let old = Fixture.model(answer: UpdateAnswer(date: Fixture.yesterday, newest: Fixture.running))
        #expect(content([.launched, .pressedUpdate, .failed(.noAnswer)], in: old) == UpdateWindowContent(
            headline: "Couldn't check.", detail: "Last checked yesterday at 09:02.", actions: [.tryAgain, .close]
        ))
        #expect(content([.launched, .pressedUpdate, .failed(.listNotSigned)]) == UpdateWindowContent(
            headline: "The list of versions didn't carry Sight's signature, so it wasn't used.",
            actions: [.tryAgain, .close]
        ))
    }

    @Test(arguments: [
        (UpdateFault.downloadFailed, "Couldn't download version 1.0.1.", [UpdateAction.tryAgain, .close]),
        (
            .downloadNotSigned,
            "The download didn't carry Sight's signature, so it wasn't installed.",
            [.tryAgain, .close]
        ),
        (.installFailed, "Couldn't install version 1.0.1.", [.tryAgain, .openDownloadPage, .close]),
    ])
    func `with an update that failed`(fault: UpdateFault, headline: String, actions: [UpdateAction]) {
        #expect(content(Self.toDownload + [.failed(fault)]) == UpdateWindowContent(
            headline: headline,
            actions: actions
        ))
    }

    @Test func `with an account that may not replace Sight`() {
        #expect(content(Self.toOffer + [.readOffer, .agreed(mayReplace: false)]) == UpdateWindowContent(
            headline: "This account can't replace Sight. An administrator can install the new version.",
            actions: [.openDownloadPage, .close]
        ))
    }
}
