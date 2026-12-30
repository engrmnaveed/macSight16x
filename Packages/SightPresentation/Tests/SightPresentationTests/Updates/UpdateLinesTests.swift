// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
@testable import SightPresentation
import Testing

/// What Settings, the menus and Glance say about updates.
@Suite(.hangCeiling)
struct UpdateLinesTests {
    private typealias Fixture = UpdateFixtures

    private func row(_ model: UpdateModel, now: Date = Fixture.now) -> UpdateLine {
        model.settingsRow(now: now, formatter: Fixture.formatter)
    }

    private func answered(hoursAgo: Double, _ newest: UpdateRelease = Fixture.running) -> UpdateAnswer {
        UpdateAnswer(date: Fixture.now.addingTimeInterval(-hoursAgo * 3600), newest: newest)
    }

    // MARK: - Settings

    /// Copy guide §10, E1: the same words after the version.
    @Test func `the row says what the copy guide says`() throws {
        let rows = try CopyGuide.table(after: "## 10. Settings")
        let caption = try #require(rows.first { $0[1].hasPrefix("Version") }?.last)
        let line = row(Fixture.model(answer: answered(hoursAgo: 1)))
        let action = try #require(line.action)
        #expect(line.text == "Up to date. Last checked today at 09:02.")
        #expect(caption == "\(line.text) · \(action.title)")
        #expect(line.isEnabled)
    }

    @Test func `the switch has the copy guide's words`() throws {
        let rows = try CopyGuide.table(after: "## 10. Settings")
        #expect(rows.contains { $0[0] == "E1 General" && $0[1] == UpdateText.checkAutomatically })
    }

    @Test func `before any answer the row says so`() {
        #expect(row(Fixture.model()).text == "Not checked yet.")
        #expect(row(Fixture.model()).action == .checkNow)
    }

    /// "Up to date" is about now. An old answer only says when it came.
    @Test func `an answer of more than two days ago is dated and says no more`() {
        #expect(row(Fixture.model(answer: answered(hoursAgo: 48))).text
            == "Up to date. Last checked Mar 10 at 10:02.")
        #expect(row(Fixture.model(answer: answered(hoursAgo: 48.1))).text
            == "Last checked Mar 10 at 09:56.")
    }

    /// The clock was set back since. How old the answer is, nobody knows.
    @Test func `an answer from the future is dated and says no more`() {
        #expect(row(Fixture.model(answer: answered(hoursAgo: -3)))
            .text == "Last checked today at 13:02.")
    }

    /// A button that is disabled loses the keyboard's focus and does not get it back, so this one stays as it is. A
    /// second press asks nothing twice.
    @Test func `while it checks the row says so and its button stays`() {
        let first = Fixture.run([.launched, .pressedCheckNow], in: Fixture.model(answer: answered(hoursAgo: 1))).model
        #expect(row(first) == UpdateLine(text: "Checking…", action: .checkNow, isEnabled: true))
        let second = Fixture.run([.pressedCheckNow], in: first)
        #expect(second.model == first && second.steps.isEmpty)
    }

    /// The press waits for the updater to end the last check. It must look taken.
    @Test func `a press that waits its turn shows as a check`() {
        let pressed = Fixture.run([.launched, .began, .nothingNewer(date: Fixture.now), .pressedCheckNow]).model
        #expect(row(pressed).text == "Checking…")
    }

    @Test func `with a newer version the row offers it`() {
        let line = row(Fixture.model(answer: answered(hoursAgo: 25, Fixture.next)))
        #expect(line == UpdateLine(
            text: "Version 1.0.1 is available.", action: .update, isEnabled: true
        ))
    }

    /// It is said for as long as "Up to date." would be.
    @Test(arguments: [
        (1, "Version 1.0.1 needs macOS 27 or later. Last checked today at 09:02."),
        (48.1, "Last checked Mar 10 at 09:56."),
    ])
    func `a newer version that this Mac can't take is named, and nothing offers it`(hoursAgo: Double, text: String) {
        let date = Fixture.now.addingTimeInterval(-hoursAgo * 3600)
        let model = Fixture.model(answer: Fixture.outOfReach(date: date))
        #expect(row(model) == UpdateLine(text: text, action: .checkNow, isEnabled: true))
        #expect(model.menuLine?.text == "Check for updates…")
        #expect(model.glanceLine == nil)
    }

    @Test func `a check that failed is said with the last answer, and can be tried again`() {
        let failed = Fixture.run(
            [.launched, .began, .failed(.noAnswer), .ended], in: Fixture.model(answer: answered(hoursAgo: 25))
        ).model
        #expect(row(failed).text == "Couldn't check. Last checked yesterday at 09:02.")
        #expect(row(failed).action == .checkNow)
        let never = Fixture.run([.launched, .began, .failed(.noAnswer), .ended]).model
        #expect(row(never).text == "Couldn't check.")
    }

    /// A list that isn't ours is worth knowing of whatever else is known. That a check had no answer is not: the
    /// version is still out, and "Update…" asks afresh.
    @Test(arguments: [
        (
            UpdateFault.listNotSigned,
            "Version 1.0.1 is available. "
                + "The list of versions didn't carry Sight's signature, so it wasn't used."
        ),
        (.noAnswer, "Version 1.0.1 is available."),
    ])
    func `with a newer version known, a list that wasn't signed is said after it`(fault: UpdateFault, text: String) {
        let failed = Fixture.run(
            [.launched, .began, .failed(fault), .ended], in: Fixture.model(answer: answered(hoursAgo: 25, Fixture.next))
        ).model
        #expect(row(failed) == UpdateLine(text: text, action: .update, isEnabled: true))
    }

    /// Nothing offers one that this Mac can't take, so the row says both: what went wrong, and what is known.
    @Test(arguments: [
        (UpdateFault.noAnswer, "Couldn't check."),
        (.listNotSigned, "The list of versions didn't carry Sight's signature, so it wasn't used."),
    ])
    func `with a newer version out of reach, a failed check hides neither thing`(fault: UpdateFault, text: String) {
        let failed = Fixture.run(
            [.launched, .began, .failed(fault), .ended],
            in: Fixture.model(answer: Fixture.outOfReach(date: Fixture.yesterday))
        ).model
        #expect(row(failed) == UpdateLine(
            text: "\(text) Version 1.0.1 needs macOS 27 or later. Last checked yesterday at 09:02.",
            action: .checkNow, isEnabled: true
        ))
        // For the same two days.
        #expect(row(failed, now: Fixture.now.addingTimeInterval(24 * 3600)).text
            == "\(text) Last checked Mar 11 at 09:02.")
    }

    /// The window can be closed while an update goes on, so what became of it is also said in the row.
    @Test(arguments: [
        (UpdateFault.downloadFailed, "Couldn't download version 1.0.1.", UpdateAction.update),
        (.installFailed, "Couldn't install version 1.0.1.", .update),
        (
            .accountMayNotReplace,
            "This account can't replace Sight. An administrator can install the new version.",
            .openDownloadPage
        ),
    ])
    func `an update that failed is said in the row`(fault: UpdateFault, text: String, action: UpdateAction) {
        let failed = Fixture.run([
            .launched, .pressedUpdate, .found(Fixture.offer, date: Fixture.now), .readOffer, .agreed(mayReplace: true),
            .failed(fault),
        ]).model
        #expect(row(failed) == UpdateLine(text: text, action: action, isEnabled: true))
    }

    /// After "Not now" the row offers the version again, and says nothing of what went wrong before.
    @Test func `a fault is over once the version is offered again`() {
        let again = Fixture.run([
            .launched, .pressedUpdate, .found(Fixture.offer, date: Fixture.now), .readOffer, .agreed(mayReplace: true),
            .failed(.downloadFailed), .ended, .pressedUpdate, .found(Fixture.offer, date: Fixture.now), .closedWindow,
            .ended,
        ]).model
        #expect(row(again).text == "Version 1.0.1 is available.")
    }

    // MARK: - Copies that cannot be updated

    @Test func `a copy built from source and one that was not moved say why`() {
        let source = Fixture.model(Fixture.setup(hasAddress: false), answer: answered(hoursAgo: 1, Fixture.next))
        #expect(row(source) == UpdateLine(
            text: "This copy was built from source. It doesn't check for updates.",
            action: nil, isEnabled: false
        ))
        let unmoved = Fixture.model(Fixture.setup(isInApplications: false), answer: answered(hoursAgo: 1, Fixture.next))
        #expect(row(unmoved) == UpdateLine(
            text: "Move Sight to Applications first.", action: nil, isEnabled: false
        ))
        for model in [source, unmoved] {
            #expect(!model.hasSwitch)
            #expect(model.menuLine == nil)
            #expect(model.glanceLine == nil)
        }
    }

    /// Demo mode shows samples, and none of them can be pressed.
    @Test func `demo mode shows every line and lets none be pressed`() throws {
        let demo = Fixture.model(
            Fixture.setup(.demo, hasAddress: false), isTold: false, answer: answered(hoursAgo: 1, Fixture.next)
        )
        let lines = try [row(demo), #require(demo.menuLine), #require(demo.glanceLine)]
        #expect(lines.map(\.text) == [
            "Version 1.0.1 is available.", "Update to version 1.0.1…", "Version 1.0.1 is available.",
        ])
        #expect(lines.allSatisfy { !$0.isEnabled })
        #expect(demo.hasSwitch)
    }

    // MARK: - The menus and Glance

    @Test func `the menus' line opens the window, with or without a newer version`() {
        #expect(Fixture.model().menuLine == UpdateLine(text: "Check for updates…", action: .update, isEnabled: true))
        #expect(Fixture.model(answer: answered(hoursAgo: 1, Fixture.next)).menuLine?.text == "Update to version 1.0.1…")
    }

    @Test func `there is a line in Glance only while a newer version is known`() {
        #expect(Fixture.model().glanceLine == nil)
        #expect(Fixture.model(answer: answered(hoursAgo: 1)).glanceLine == nil)
        #expect(Fixture.model(answer: answered(hoursAgo: 1, Fixture.next)).glanceLine
            == UpdateLine(text: "Version 1.0.1 is available.", action: .update, isEnabled: true))
    }

    @Test func `the menus' line comes with the first run left, or with the updater started in Settings`() {
        let start = Fixture.model(isTold: false)
        #expect(start.menuLine == nil)
        #expect(Fixture.run([.chosen(isAutomatic: false)], in: start).model.menuLine == nil)
        #expect(Fixture.run([.chosen(isAutomatic: false), .told], in: start).model.menuLine != nil)
        #expect(Fixture.run([.pressedCheckNow], in: start).model.menuLine != nil)
    }
}
