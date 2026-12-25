// SPDX-License-Identifier: Apache-2.0

import Testing

// Reads: App

/// How the app joins the Privacy and data tab, read from its sources (docs/engineering/views.md §20.7). It is demo
/// mode's alone, and nothing in the app can delete the record or change a list of browsers yet.
struct PrivacyAndDataSourceTests {
    /// What deletes the record and what keeps the list are protocols. With no type of the app's behind either, no press
    /// of a button can reach a record. The first that comes, with "Delete everything" in live mode, comes past this.
    @Test(arguments: ["RecordEraser", "BrowserListService"])
    func `nothing in the app deletes a record or changes a list of browsers`(service: String) throws {
        #expect(try SettingsWindowSourceTests.files(with: service).isEmpty)
    }

    /// Both models are made in one place, demo mode's, with nothing to act on.
    @Test func `the two models are demo mode's`() throws {
        #expect(try SettingsWindowSourceTests.lines { line in
            ["DeleteEverythingModel(", "BrowserListModel(", "DemoBrowsers."].contains { line.contains($0) }
        } == [
            "PrivacyAndDataSettings.swift: let deleting = DeleteEverythingModel(eraser: nil)",
            "PrivacyAndDataSettings.swift: let browsers = BrowserListModel(demo: DemoBrowsers.list)",
        ])
    }

    /// The tab is there where demo mode's day is. The app's own tests hold which tabs a window then has
    /// (`SettingsTabsTests`).
    @Test func `the tab is given to Settings with demo mode's day, and else not`() throws {
        #expect(try SettingsWindowSourceTests.lines { $0.contains("DemoPrivacyAndData") } == [
            "PrivacyAndDataSettings.swift: let demo: DemoPrivacyAndData",
            "PrivacyAndDataSettings.swift: struct DemoPrivacyAndData {",
            "SettingsWindowController.swift: private let demo: DemoPrivacyAndData?",
            "SettingsWindowController.swift: demo = day.map(DemoPrivacyAndData.init)",
        ])
        #expect(try SettingsWindowSourceTests.lines { $0.contains("DemoDay(") } == [
            "AppDelegate.swift: let day = demo.map { "
                + "DemoDay(session: $0, observer: DemoMode.observer(in: arguments)) }",
        ])
    }

    /// The sheets' answers and what the page says are the models' own, and what demo mode says of the checks.
    @Test func `the tab draws what the two models say`() throws {
        #expect(try SettingsWindowSourceTests.holds([
            "deleting: demo.deleting, browsers: demo.browsers, checks: .demoMode, now: time, formatter: formatter",
            "),",
            "question: demo.deleting.settingsQuestion,",
            "browsers: demo.browsers.page(demo.day.context.sentences),",
            "actions: PrivacyAndDataActions(deleting: demo.deleting, browsers: demo.browsers)",
        ], in: "PrivacyAndDataSettings.swift"))
    }
}
