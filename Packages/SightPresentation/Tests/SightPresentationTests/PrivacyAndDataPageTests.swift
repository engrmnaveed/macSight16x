// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightDemo
import SightExplain
@testable import SightPresentation
@testable import SightUI
import Testing

/// What the tab for privacy and data draws of its two models (docs/engineering/views.md §20.7), as whole values. The
/// samples that the previews and the reference images draw are held to it, so a picture never says what the tab does
/// not. The record and the list are made up.
@Suite(.hangCeiling)
@MainActor
struct PrivacyAndDataPageTests {
    private typealias Samples = PrivacyAndDataSamples

    /// 10:02 on some day, with the clock of 24 hours the pictures have.
    static let now = UpdateFixtures.now
    static let formatter = UpdateFixtures.formatter

    static let never = RecordStanding.open(deleted: nil, leftovers: nil)

    @Test func `deletion and choosing or changing a browser exclude each other through the last reply`() async {
        let list = ScriptedBrowserList([])
        let eraser = ScriptedEraser(Self.never)
        let browsers = BrowserListModel(service: list)
        let deleting = DeleteEverythingModel(eraser: eraser, browsers: browsers)
        let actions = PrivacyAndDataActions(deleting: deleting, browsers: browsers)
        actions.browsers.opened()
        await browsers.task?.value
        #expect(list.looks == 1)
        list.choice = .app(BrowserCandidate(number: 1, name: ObservedString("Reader")))
        list.gate.hold()
        browsers.add()
        await list.gate.began()
        deleting.ask()
        #expect(deleting.stage == .idle)
        list.gate.letGo()
        await browsers.task?.value
        #expect(!deleting.canAsk)
        list.gate.hold()
        browsers.confirm()
        await list.gate.began()
        browsers.closed()
        #expect(!page(deleting, browsers).yourData.isEnabled)
        #expect(page(deleting, browsers).browsers.status == nil)
        list.gate.letGo()
        await browsers.task?.value
        deleting.ask()
        #expect(!browsers.canChange)
        #expect(page(deleting, browsers).browsers.status == nil)
        eraser.gate.hold()
        deleting.confirm()
        await eraser.gate.began()
        deleting.closed()
        await browsers.refresh()
        browsers.add()
        browsers.remove(.init(1))
        #expect(!page(deleting, browsers).browsers.isEnabled)
        #expect(list.looks == 1 && browsers.stage == .list)
        eraser.gate.letGo()
        await deleting.task?.value
        #expect(browsers.canChange && deleting.canAsk)
    }

    static let checked = WhatLeaves.UpdateChecks.automatic(
        title: UpdateText.checkAutomatically, sentence: UpdateText.whatACheckSends
    )

    private func page(
        _ deleting: DeleteEverythingModel,
        _ browsers: BrowserListModel? = nil,
        checks: WhatLeaves.UpdateChecks = checked
    ) -> PrivacyAndDataPage {
        PrivacyAndDataPage(
            deleting: deleting,
            browsers: browsers ?? BrowserListModel(service: ScriptedBrowserList(BrowserListPageTests.known)),
            checks: checks,
            now: Self.now,
            formatter: Self.formatter
        )
    }

    // MARK: The page

    @Test func `the page as it is on most days`() {
        #expect(page(DeleteEverythingModel(eraser: ScriptedEraser(Self.never))) == Samples.page)
    }

    @Test(arguments: [false, true])
    func `the list says why it is off only until deletion ends`(fails: Bool) async {
        let eraser = ScriptedEraser(Self.never, afterErasing: fails ? nil : Self.never)
        eraser.failure = .noRoom
        let browsers = BrowserListModel(service: ScriptedBrowserList(BrowserListPageTests.known))
        let model = DeleteEverythingModel(eraser: eraser, browsers: browsers)
        eraser.gate.hold()
        model.ask()
        model.confirm()
        await eraser.gate.began()
        #expect(page(model, browsers) == Samples.page(Samples.deleting))
        #expect(page(model, browsers, checks: .builtFromSource)
            == Samples.page(Samples.deleting, requests: Samples.requestsFromSource))
        eraser.gate.letGo()
        await model.task?.value
        #expect(page(model, browsers) == (fails ? Samples.page(Samples.deletedNothing) : Samples.page))
    }

    @Test func `with copies left, and the checks for updates off`() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let deleted = try #require(calendar.date(bySettingHour: 9, minute: 12, second: 0, of: Self.now))
        let eraser = ScriptedEraser(.open(deleted: deleted, leftovers: .noRoom))
        #expect(page(DeleteEverythingModel(eraser: eraser), checks: .off(title: UpdateText.checkAutomatically))
            == Samples.page(Samples.deletedWithCopiesLeft, requests: Samples.requestsWithChecksOff))
    }

    @Test func `in demo mode`() {
        #expect(page(DeleteEverythingModel(eraser: nil), checks: .demoMode)
            == Samples.page(Samples.deletesNothingInDemoMode, requests: Samples.requestsInDemoMode))
    }

    /// Made as the app makes it (`DemoPrivacyAndData`), over the list that demo mode has: nothing can be asked, and the
    /// list can be looked at and not changed.
    @Test func `demo mode's own tab, and its list`() {
        let deleting = DeleteEverythingModel(eraser: nil)
        let browsers = BrowserListModel(demo: DemoBrowsers.list)
        let page = page(deleting, browsers, checks: .demoMode)
        #expect(page == Samples.page(Samples.deletesNothingInDemoMode, requests: Samples.requestsInDemoMode))
        #expect(page.browsers.isEnabled && !page.yourData.isEnabled)
        let list = browsers.page(BrowserListPageTests.context)
        #expect(list.rows == Array(BrowserListSamples.known.prefix(7)))
        #expect(!list.canChange && list.line == BrowserListSamples.inDemoMode.line)
        let actions = PrivacyAndDataActions(deleting: deleting, browsers: browsers)
        actions.deleting.ask()
        actions.browsers.add()
        actions.browsers.remove(1)
        #expect(deleting.settingsQuestion == nil)
        #expect(browsers.page(BrowserListPageTests.context) == list)
    }

    /// Before the list is known there is nothing to show, and the caption gives no number.
    @Test func `the button that shows the list waits for a list`() {
        let service = ScriptedBrowserList(nil)
        let model = BrowserListModel(service: service)
        let deleting = DeleteEverythingModel(eraser: ScriptedEraser(Self.never))
        let before = page(deleting, model).browsers
        #expect(!before.isEnabled)
        #expect(before.caption == BrowserListText.rowCaption(nil, formatter: Self.formatter))
        service.browsers = BrowserListPageTests.known
        #expect(page(deleting, model).browsers == Samples.browsers)
        // Demo mode's list can be looked at.
        #expect(page(deleting, BrowserListModel(demo: BrowserListPageTests.known)).browsers == Samples.browsers)
    }

    // MARK: The question

    @Test func `the question stands only while it is asked`() async {
        let eraser = ScriptedEraser(Self.never, afterErasing: Self.never)
        let model = DeleteEverythingModel(eraser: eraser)
        #expect(model.settingsQuestion == nil)
        model.ask()
        #expect(model.settingsQuestion == Samples.deleteQuestion)
        eraser.gate.hold()
        model.confirm()
        await eraser.gate.began()
        #expect(model.settingsQuestion == nil)
        eraser.gate.letGo()
        await model.task?.value
        #expect(model.settingsQuestion == nil)
    }

    // MARK: What the page asks of the models

    @Test func `each button of the row and its question does what its words say`() async {
        let eraser = ScriptedEraser(Self.never, afterErasing: Self.never)
        let model = DeleteEverythingModel(eraser: eraser)
        let list = BrowserListModel(service: ScriptedBrowserList(nil))
        let actions = PrivacyAndDataActions(deleting: model, browsers: list).deleting
        actions.ask()
        #expect(model.stage == .asking)
        actions.cancel()
        #expect(model.stage == .idle)
        actions.ask()
        actions.confirm()
        // The sheet goes once it is answered, and says so as a cancel. That undoes nothing.
        actions.cancel()
        #expect(model.stage == .deleting)
        await model.task?.value
        #expect(eraser.erasures == 1 && model.stage == .idle)
    }

    @Test func `each button of the list and its questions does what its words say`() async throws {
        let service = ScriptedBrowserList(BrowserListPageTests.all)
        service.choice = .app(BrowserListModelTests.orbit)
        let model = BrowserListModel(service: service)
        let actions = PrivacyAndDataActions(deleting: DeleteEverythingModel(eraser: nil), browsers: model).browsers

        actions.add()
        await model.task?.value
        #expect(model.stage == .adding(BrowserListModelTests.orbit))
        actions.confirm()
        await model.task?.value
        #expect(service.calls == [.choose, .add(BrowserListModelTests.orbit)])

        // The row that was pressed is the one that is asked about, though two have one name.
        let rows = model.page(BrowserListPageTests.context).rows.filter(\.canRemove)
        let row = try #require(rows.last { $0.place?.spoken.contains("Archive") == true })
        actions.remove(row.id)
        #expect(model.stage == .removing(BrowserListPageTests.all[11]))
        actions.cancel()
        #expect(model.stage == .list)
        actions.remove(row.id)
        actions.closed()
        #expect(model.stage == .list)
        actions.remove(row.id)
        actions.confirm()
        await model.task?.value
        #expect(service.calls.last == .remove(BrowserListPageTests.all[11].id))
    }
}
