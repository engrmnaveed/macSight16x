// SPDX-License-Identifier: Apache-2.0

import Foundation
import Testing

// Reads: App

/// How the app joins the updates to its window, its menus, Glance and Settings, read from its sources
/// (docs/engineering/views.md §19.8). No package has the app's windows, and no test may ask for updates. So these tests
/// hold the lines that join them. They do not show that macOS does as it is told: a person does (§19.9).
@Suite(.hangCeiling)
struct UpdateWindowSourceTests {
    private typealias App = SettingsWindowSourceTests

    // MARK: One place

    @Test(arguments: [
        ("AppUpdates.ofTheApp(", "AppDelegate.swift"),
        ("UpdateAnswerStore(", "AppUpdates+App.swift"),
        ("SightProduct.downloadPage", "AppUpdates+App.swift"),
        ("UpdateWindowController(", "AppDelegate.swift"),
        (".handle(.launched)", "AppDelegate.swift"),
        (".windowPage(", "UpdateWindowController.swift"),
    ])
    func `one file of the app does it`(text: String, file: String) throws {
        #expect(try App.files(with: text) == [file])
    }

    /// Nobody was told what a check sends before the first run says it, so no start of the app starts the updater yet.
    @Test func `the updates of the app begin with nobody told, and with a sample for demo mode`() throws {
        #expect(try App.holds([
            "launch: isDemo ? .demo : .live, info: Bundle.main.infoDictionary ?? [:], isInApplications: AppPlace.lasts",
            ")",
            "guard let setup else { return nil }",
            "return AppUpdates(",
            "setup: setup,",
            "isTold: false,",
            "answers: UpdateAnswerStore(storage: UserDefaults.standard),",
            "sample: UpdateAnswer(date: now().addingTimeInterval(-sampleAge), newest: setup.running),",
            "acts: acts,",
            "now: now,",
            "makeService: { SparkleUpdater(storage: UserDefaults.standard) }",
            ")",
        ], in: "AppUpdates+App.swift"))
        // Told last, once everything that shows them is in place.
        #expect(try App.holds([
            "wiring.start()", "feed.start(following: shared.settings)", "updates?.handle(.launched)", "}",
        ], in: "AppDelegate.swift"))
    }

    // MARK: What the updates ask of the app

    @Test func `each thing they ask for is done`() throws {
        #expect(try App.holds([
            "let updates = AppUpdates.ofTheApp(isDemo: wiring.isDemo, now: wiring.now, acts: AppUpdates.Acts(",
            "showWindow: { [weak self] in self?.updateWindow?.show() },",
            "closeWindow: { [weak self] in self?.updateWindow?.close() },",
            "openDownloadPage: { AppUpdates.openDownloadPage() },",
            "sayAnswer: { [weak self] in self?.settingsWindow?.sayUpdates() }",
            "))",
            "updateWindow = updates.map { UpdateWindowController(updates: $0, now: wiring.now, windows: windows) }",
            "updatesHandle.updates = updates",
            "return updates",
        ], in: "AppDelegate.swift"))
        #expect(try App.holds([
            "static func openDownloadPage() {",
            "if let page = URL(string: SightProduct.downloadPage) {",
            "NSWorkspace.shared.open(page)",
        ], in: "AppUpdates+App.swift"))
    }

    /// The words that the row has by then, and nothing while nobody can see it.
    @Test func `the answer to Check now is said while Settings is open`() throws {
        #expect(try App.holds([
            "func sayUpdates() {",
            "guard window != nil, let updates else { return }",
            "let formatter = EnvironmentValues().sightFormatter",
            "Announcement.post(updates.model.settingsRow(now: now(), formatter: formatter).text)",
            "}",
        ], in: "SettingsWindowController.swift"))
    }

    // MARK: The ways in

    @Test func `the card in Settings asks the updates for what it says`() throws {
        #expect(try App.holds([
            "setAutomaticUpdates: { [updates] in updates?.handle(.turned(isAutomatic: $0)) },",
            "pressUpdates: { [updates] in updates?.pressSettingsRow() }",
        ], in: "GeneralSettings.swift"))
    }

    @Test func `the menu bar item's menu has the line as it stands when the menu opens`() throws {
        let file = "StatusItemController.swift"
        for lines in [
            [
                "func menuNeedsUpdate(_ menu: NSMenu) {", "let line = updates?.model.menuLine",
                "let item = menu.item(withTag: Self.updateTag)", #"item?.title = line?.text ?? """#,
                "item?.isHidden = line == nil", "}",
            ],
            [
                "func validateMenuItem(_ item: NSMenuItem) -> Bool {",
                "item.tag != Self.updateTag || updates?.model.menuLine?.isEnabled == true", "}",
            ],
            ["@objc private func openUpdate(_: NSMenuItem) {", "updates?.press(.update)", "}"],
            [
                #"let update = NSMenuItem(title: "", action: #selector(openUpdate(_:)), keyEquivalent: "")"#,
                "update.tag = updateTag", "update.isHidden = true", "menu.addItem(update)",
            ],
            ["menu.item(withTag: Self.updateTag)?.target = self"],
        ] {
            #expect(try App.holds(lines, in: file), "\(lines[0])")
        }
        #expect(try App.holds(["glance.updates = updates", "controller.updates = updates"], in: "AppDelegate.swift"))
    }

    @Test func `the app menu has it too, under About`() throws {
        #expect(try App.holds([
            "CommandGroup(after: .appInfo) {",
            "if let updates = handle.updates, let line = updates.model.menuLine {",
            "Button(line.text) { updates.press(.update) }",
            ".disabled(!line.isEnabled)",
        ], in: "UpdateCommands.swift"))
        #expect(try App.holds(["UpdateCommands(handle: appDelegate.updatesHandle)"], in: "SightApp.swift"))
    }

    /// Glance closes first, as it does for the main window.
    @Test func `the line in Glance opens the window and closes Glance`() throws {
        #expect(try App.holds([
            "private func openUpdate() {", "handle(.openingApp)", "updates?.press(.update)", "}",
        ], in: "GlanceController.swift"))
        #expect(try App.holds(["onOpenUpdate: { [weak self] in self?.openUpdate() }"], in: "GlanceController.swift"))
        #expect(try App.holds([
            "content, actors: feed.agents.actors, isStatusKnown: feed.agents.isStatusKnown,",
            "update: updates?.model.glanceUpdate, heightLimit: heightLimit, actions: actions",
        ], in: "GlanceController.swift"))
    }

    // MARK: The window

    /// The window follows its content from then on. Before it was laid out the content has no size.
    @Test func `the window is measured before it is put in the middle of the screen`() throws {
        #expect(try App.holds([
            "window.setContentSize(hosting.sizeThatFits(in: room))", "window.center()", "return window",
        ], in: "UpdateWindowController.swift"))
        #expect(try App.holds(["hosting.sizingOptions = .preferredContentSize"], in: "UpdateWindowController.swift"))
    }

    /// The model is told whoever closed it, after the window is let go: else closing it once more would begin again.
    @Test func `closing the window tells the model`() throws {
        #expect(try App.holds([
            "func windowWillClose(_: Notification) {",
            "let closing = window",
            "window = nil",
            "windows.closed(.update)",
            "updates.handle(.closedWindow)",
        ], in: "UpdateWindowController.swift"))
        // The window tells the controller, and closing it is more than taking it off the screen.
        #expect(try App.holds(["window.delegate = self"], in: "UpdateWindowController.swift"))
        #expect(try App.holds(["func close() {", "window?.close()", "}"], in: "UpdateWindowController.swift"))
    }

    /// AppKit sends a key that is held down again and again. A Return that was meant for "Try again" would go on to
    /// press what comes in its place. Only the keys that press nothing may go on.
    @Test func `a key that is held down presses nothing`() throws {
        for lines in [
            [
                "let window = UpdateWindow("
                    + "contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: true)",
            ],
            [
                "override func sendEvent(_ event: NSEvent) {",
                "guard !Self.isHeld(event) else { return }",
                "super.sendEvent(event)",
            ],
            [
                "override func performKeyEquivalent(with event: NSEvent) -> Bool {",
                "Self.isHeld(event) || super.performKeyEquivalent(with: event)",
            ],
            [
                "guard event.type == .keyDown, event.isARepeat else { return false }",
                "return event.specialKey.map { !moving.contains($0) } ?? true",
            ],
            [
                "private static let moving: Set<NSEvent.SpecialKey> = [",
                ".upArrow, .downArrow, .leftArrow, .rightArrow, .pageUp, .pageDown, .home, .end, .tab, .backTab,",
                "]",
            ],
        ] {
            #expect(try App.holds(lines, in: "UpdateWindowController.swift"), "\(lines[0])")
        }
    }

    /// The time to read an offer begins as it is drawn, and again as the window comes to the front. The page is made
    /// again once that time is over (`TimedContentTests`), or Return would press nothing until the next minute.
    @Test func `an offer that comes before the person is said to the model`() throws {
        #expect(try App.holds([
            "windows.cameForward(.update)",
            "updates.showedOffer()",
            "}",
        ], in: "UpdateWindowController.swift"))
        #expect(try App.holds([
            ".onChange(of: model.isOfferNew, initial: true) { _, isNew in",
            "if isNew {",
            "updates.showedOffer()",
        ], in: "UpdateWindowController.swift"))
        #expect(try App.holds([
            "let model = updates.model",
            "TimedContent(againAt: model.armsAt, now: now) { time in",
            "if let page = model.windowPage(now: time, formatter: formatter) {",
            "UpdateWindowView(page) { [updates] in updates.press($0) }",
        ], in: "UpdateWindowController.swift"))
    }

    // MARK: The words' time

    /// "Today" becomes "yesterday" with no change of the model.
    @Test func `the card in Settings is made again each minute`() throws {
        #expect(try App.holds([
            "TimedContent(now: now) { time in", "GeneralSettingsView(",
        ], in: "GeneralSettings.swift"))
        #expect(try App.holds([
            "updates: updates?.model.updateSettings(now: time, formatter: formatter),",
        ], in: "GeneralSettings.swift"))
    }

    // MARK: Quitting

    /// A version that is ready is installed as Sight quits, unless it is given up first. The quit waits for that, and
    /// not longer than for the end of everything else.
    @Test func `a quit ends what is under way about updates, and waits for it`() throws {
        #expect(try App.holds([
            "Task {",
            "async let updatesEnd = updatesHandle.updates?.stopUpdates(within: Self.stopLimit)",
            "await wiring.stop(within: Self.stopLimit)",
            "_ = await updatesEnd",
            "NSApplication.shared.reply(toApplicationShouldTerminate: true)",
            "}",
            "return .terminateLater",
        ], in: "AppDelegate.swift"))
        #expect(try App.holds(["private static let stopLimit: Duration = .seconds(2)"], in: "AppDelegate.swift"))
    }
}
