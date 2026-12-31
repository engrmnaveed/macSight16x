// SPDX-License-Identifier: Apache-2.0

import Foundation
import Testing

// Reads: App

/// How the app joins Settings to macOS, read from its sources (docs/engineering/views.md §17.4). No package has the
/// app's windows or its way to the login items, and no test may add a login item to the Mac it runs on. So these tests
/// hold what has one place, what demo mode is not given, and what is never saved. They do not show that macOS does as
/// it is told: a person does (views.md §17.8).
@Suite(.hangCeiling)
struct SettingsWindowSourceTests {
    /// Every Swift file of the app, by its name, with its lines of code.
    private static func sources() throws -> [(file: String, code: [String])] {
        try FileManager.default.subpathsOfDirectory(atPath: ActivityDemoTests.root.appending(path: "App").path)
            .filter { $0.hasSuffix(".swift") }
            .sorted()
            .map { try ($0, HoldWindowSourceTests.code($0)) }
    }

    /// The files of the app in which a line of code has a text.
    static func files(with text: String) throws -> [String] {
        try sources().filter { source in
            source.code.contains { line in
                // A call to LoginItem(), excluding the names turnOnLoginItem and turnOffLoginItem.
                text == "LoginItem()" ? line.contains(/\bLoginItem\s*\(/) : line.contains(text)
            }
        }.map(\.file)
    }

    /// Every line of the app's code that is asked for, each after its file's name.
    static func lines(where isMeant: (String) -> Bool) throws -> [String] {
        try sources().flatMap { file, code in code.filter(isMeant).map { "\(file): \($0)" } }
    }

    /// Whether lines stand in a file whole, in their order and once.
    static func holds(_ lines: [String], in file: String) throws -> Bool {
        let code = try HoldWindowSourceTests.code(file)
        return code.indices.count { code[$0...].starts(with: lines) } == 1
    }
}

extension SettingsWindowSourceTests {
    // MARK: One place

    @Test(arguments: [
        ("LoginItem()", "WindowsShare.swift"),
        ("LoginItemModel(", "WindowsShare.swift"),
        ("AppSettings(", "WindowsShare.swift"),
        ("= .ofTheApp()", "WindowsShare.swift"),
        ("WindowsShare(", "AppDelegate.swift"),
        ("setActivationPolicy(", "OpenWindows+Policy.swift"),
        ("NSApplication.shared.appearance", "AppAppearance.swift"),
    ])
    func `one file of the app does it`(text: String, file: String) throws {
        #expect(try Self.files(with: text) == [file])
    }

    /// Whether macOS opens Sight again at login because it ran when the person logged out is not known yet, so nothing
    /// changes what macOS does there.
    @Test func `the app leaves what macOS reopens at login alone`() throws {
        #expect(try Self.files(with: "RelaunchOnLogin").isEmpty)
    }

    // MARK: Demo mode

    @Test func `demo mode is given no settings and no way to the login items`() throws {
        #expect(try Self.holds([
            "demo = Self.demoSession(arguments)",
            "let shared = WindowsShare(isDemo: demo != nil)",
            "appearance = AppAppearance(settings: shared.settings)",
        ], in: "AppDelegate.swift"))
        #expect(try Self.holds([
            "init(isDemo: Bool) {",
            "settings = AppSettings(storage: isDemo ? nil : UserDefaults.standard, meterRows: MeterSources.rows)",
            "loginItem = LoginItemModel(service: isDemo ? nil : LoginItem())",
            "loginItem.onAnnounce = { Announcement.post($0) }",
            "windows = .ofTheApp()",
            "}",
        ], in: "WindowsShare.swift"))
    }

    // MARK: The row for opening at login, and the appearance

    /// The switch shows off for an unfamiliar status. Preserve that reading for the uninstall.
    @Test func `the login item is on only when macOS says that it is enabled`() throws {
        #expect(try Self.holds([
            "switch status {",
            "case .enabled: .opensAtLogin",
            "case .requiresApproval: .offInSystemSettings",
            "case .notRegistered, .notFound: .off",
            "@unknown default: .unknown",
            "}",
        ], in: "LoginItem.swift"))
        #expect(try Self.holds(["return values?.volumeIsReadOnly != true"], in: "AppPlace.swift"))
        #expect(try Self.files(with: "volumeIsReadOnly") == ["AppPlace.swift", "Uninstall/UninstallBundle.swift"])
    }

    @Test func `the switch asks macOS for what it shows`() throws {
        #expect(try Self.holds([
            "setLoginItem: { [loginItem] isOn in Task { await loginItem.set(isOn) } },",
            "openLoginItems: { [loginItem] in loginItem.openSystemSettings() },",
        ], in: "GeneralSettings.swift"))
        #expect(try Self.holds([
            "func turnOn() async {", "do {", "try SMAppService.mainApp.register()", "} catch {",
        ], in: "LoginItem.swift"))
        #expect(try Self.holds([
            "func turnOff() async {", "do {", "try await SMAppService.mainApp.unregister()", "} catch {",
        ], in: "LoginItem.swift"))
    }

    /// The model calls it when the person presses the button. A refusal opens nothing by itself.
    @Test func `one function opens System Settings, and nothing else in the file calls it`() throws {
        let opening = try HoldWindowSourceTests.code("LoginItem.swift").filter { $0.contains("penSystemSettings") }
        #expect(opening == ["func openSystemSettings() {", "SMAppService.openSystemSettingsLoginItems()"])
    }

    /// The hold prompt's words are said the same way: a hold has half a minute.
    @Test func `an announcement is said before whatever else waits to be said`() throws {
        #expect(try Self.holds([
            "static func post(_ words: String) {",
            "NSAccessibility.post(element: NSApplication.shared, notification: .announcementRequested, userInfo: [",
            ".announcement: words,",
            ".priority: NSAccessibilityPriorityLevel.high.rawValue,",
            "])",
            "}",
        ], in: "Announcement.swift"))
        #expect(try Self.files(with: "NSAccessibility.post(") == ["Announcement.swift"])
    }

    /// Without the first the switch could never be used, and without the second a choice made in System Settings would
    /// not show.
    @Test func `the row is read as the tab appears and each time Sight becomes active`() throws {
        #expect(try Self.holds([")", "}", ".reads(loginItem)", "}"], in: "GeneralSettings.swift"))
        #expect(try Self.holds([
            "task {",
            "await loginItem.windowOpened()",
            "let activations = NotificationCenter.default",
            ".notifications(named: NSApplication.didBecomeActiveNotification)",
            ".map { _ in }",
            "for await _ in activations {",
            "await loginItem.refresh()",
        ], in: "GeneralSettings.swift"))
    }

    /// `Following` takes the choice as it stands and again each time it changes (`FollowingTests`).
    @Test func `every choice of an appearance is taken, not the first alone`() throws {
        #expect(try Self.holds(["private let following: Following<AppearanceChoice>"], in: "AppAppearance.swift"))
        #expect(try Self.holds([
            "following = Following { settings.appearance } take: { choice in",
            "NSApplication.shared.appearance = Self.appearance(for: choice)",
            "}",
        ], in: "AppAppearance.swift"))
    }

    // MARK: The meter

    /// The meter in the menu bar follows the same choices the tab shows, from the start: they are made once in the app,
    /// and no other way to give the meter its rows is public (`MeterPresenter`, `MeterFeed`).
    @Test func `the meter and the Menu bar tab have one set of choices`() throws {
        for made in ["WindowsShare(", "AppSettings("] {
            #expect(try Self.sources().flatMap(\.code).count { $0.contains(made) } == 1, "\(made)")
        }
        #expect(try Self.holds(["feed.start(following: shared.settings)"], in: "AppDelegate.swift"))
        #expect(try Self.holds([
            "case .menuBar:", "self.item(showing: MenuBarSettings(settings: shared.settings))",
        ], in: "SettingsWindowController.swift"))
        #expect(try Self.holds([
            "@Bindable var settings: AppSettings", "var body: some View {",
            "MenuBarSettingsView(meter: $settings.meter, pace: $settings.meterPace)", "}",
        ], in: "MenuBarSettings.swift"))
    }

    // MARK: The ways in

    /// The app's own tests hold the rest of Glance's part: that the key closes it and then asks for Settings.
    @Test func `the menu bar item's menu and Glance open Settings`() throws {
        #expect(try Self.holds([
            "@objc private func openSettings(_: NSMenuItem) {", "onOpenSettings?()", "}",
        ], in: "StatusItemController.swift"))
        #expect(try Self.holds([
            "title: StatusItemText.openSettings,", "action: #selector(openSettings(_:)),", #"keyEquivalent: ",""#, ")",
            "settings.tag = openSettingsTag",
        ], in: "StatusItemController.swift"))
        #expect(try Self.holds([
            "menu.item(withTag: Self.openSettingsTag)?.target = self",
        ], in: "StatusItemController.swift"))
        #expect(try Self.holds([
            "item.onOpenSettings = { [weak settingsWindow] in settingsWindow?.show() }",
            "glance.onOpenSettings = { [weak settingsWindow] in settingsWindow?.show() }",
            "return settingsWindow",
        ], in: "AppDelegate.swift"))
        #expect(try Self.holds([
            "let settings = SettingsWindowController(shared, updates, day, live: pages?.privacy, now: wiring.now)",
            "settingsWindow = joined(settings, to: controller, glance)",
        ], in: "AppDelegate.swift"))
    }

    @Test func `the app menu and Command-comma open it too`() throws {
        #expect(try Self.holds([
            "CommandGroup(replacing: .appSettings) {", "Button(StatusItemText.openSettings) {",
            "appDelegate.showSettings()", "}", #".keyboardShortcut(",", modifiers: .command)"#, "}",
        ], in: "SightApp.swift"))
        #expect(try Self.holds(["func showSettings() {", "settingsWindow?.show()", "}"], in: "AppDelegate.swift"))
    }

    // MARK: The window

    /// Without it the window keeps the size of the tab it opened with. The app's own tests hold the limit that every
    /// tab has (`SettingsRoomTests`).
    @Test func `the window takes the size of the tab that is open`() throws {
        #expect(try Self.holds([
            "private func item(showing content: some View) -> NSTabViewItem {",
            "let hosting = NSHostingController(rootView: LimitedTab(room: room, content: content))",
            "hosting.sizingOptions = .preferredContentSize",
            "return NSTabViewItem(viewController: hosting)",
            "}",
        ], in: "SettingsWindowController.swift"))
    }

    /// Every titled window of Sight's is of the one kind that macOS never brings back by itself.
    @Test func `no window of Sight's is restored`() throws {
        #expect(try Self.holds(["isRestorable = false"], in: "SightWindow.swift"))
        #expect(try Self.files(with: "isRestorable") == ["SightWindow.swift"])
        #expect(try Self.files(with: ": NSWindow {") == ["SightWindow.swift"])
        #expect(try Self.files(with: " NSWindow(").isEmpty)
    }

    /// The key comes by both ways, and AppKit's own `keyDown` makes the sound. The main window alone does more with it,
    /// and Glance's panel is no titled window. The notices' sheet closes on it (`GeneralSettingsAccessibilityTests`).
    @Test func `the Escape key in a titled window does nothing and is not left to AppKit`() throws {
        #expect(try Self.holds([
            "override func cancelOperation(_: Any?) {}",
            "override func keyDown(with event: NSEvent) {",
            #"let isEscape = event.charactersIgnoringModifiers == "\u{1B}""#,
            "if !isEscape || !event.heldKeys.isEmpty {",
            "super.keyDown(with: event)",
            "}",
            "}",
        ], in: "SightWindow.swift"))
        #expect(try Self.holds([
            "override func cancelOperation(_: Any?) {", "_ = onEscape?()", "}",
        ], in: "MainWindow.swift"))
        #expect(try Self.files(with: "func cancelOperation(") == [
            "GlancePanel.swift", "MainWindow.swift", "SightWindow.swift",
        ])
        #expect(try Self.files(with: "func keyDown(") == ["GlancePanel.swift", "HelpWindow.swift", "SightWindow.swift"])
        // The help's window scrolls its page by some keys, and leaves all others to what is above, Escape among them
        // (`HelpWindowTests`, in `Tests/App`).
        #expect(try Self.holds([
            "override func keyDown(with event: NSEvent) {",
            "if !scrolls(by: event) {",
            "super.keyDown(with: event)",
            "}",
            "}",
        ], in: "HelpWindow.swift"))
    }

    /// SwiftUI has ways of its own to the key, and they run only while the keyboard's focus is on the view that has
    /// them. The window of the app's own tests is never shown and has no focus, so it cannot see them
    /// (`SightWindowTests`). These are all the views that ask for a key beside the two arrows: none is in Settings,
    /// which Escape does not close, and whoever adds one comes past this list.
    @Test func `no view of Settings asks for the Escape key`() throws {
        let ways = ["onExitCommand", "onKeyPress", "onCommand("]
        let arrows = [".onKeyPress(.upArrow)", ".onKeyPress(.downArrow)"]
        let found = try ProductSources.files(in: "App", "Packages/SightUI/Sources").flatMap { file in
            file.text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { line in !line.hasPrefix("//") && ways.contains { line.contains($0) } }
                .filter { line in !arrows.contains { line.hasPrefix($0) } }
                .map { "\(file.path.split(separator: "/").suffix(2).joined(separator: "/")): \($0)" }
        }
        #expect(found == [
            "Activity/ActivityTableView.swift: .onKeyPress(.escape) { answer(.escape, place) }",
            "Connections/ConnectionsView.swift: "
                + ".onKeyPress(.escape) { answer(.escape).handled ? .handled : .ignored }",
            "System/CPUDetailView.swift: .onExitCommand(perform: onBack)",
        ])
    }

    /// A sheet that is up would keep Sight from quitting, and a logout and an update that is being installed with it.
    @Test func `no sheet keeps the app from quitting`() throws {
        #expect(try Self.holds([
            "sheetWindow.preventsApplicationTerminationWhenModal = false",
            "super.beginSheet(sheetWindow, completionHandler: handler)",
        ], in: "SightWindow.swift"))
        #expect(try Self.files(with: "func beginSheet(") == ["SightWindow.swift"])
    }

    /// Nothing of these windows is kept, so nothing of them can come back after an uninstall. That the first run is
    /// done is its rules' to keep (`FirstRunModelTests`).
    @Test(arguments: ["UserDefaults", "AutosaveName", "saveFrame", "setFrameUsingName", "AppStorage", "SceneStorage"])
    func `the windows of Settings, of the help, of updates and of the first run save nothing`(text: String) throws {
        for file in [
            "SettingsWindowController.swift", "GeneralSettings.swift", "MenuBarSettings.swift",
            "PrivacyAndDataSettings.swift", "SettingsRoom.swift", "SightWindow.swift", "UpdateWindowController.swift",
            "OnePressWindow.swift", "FirstRunWindowController.swift", "HelpWindowController.swift", "HelpWindow.swift",
            "Uninstall/UninstallRun.swift",
        ] {
            #expect(try !HoldWindowSourceTests.code(file).contains { $0.contains(text) }, "\(file)")
        }
    }

    /// Each window tells the shared count: once as it is shown, once as the person goes to it, once as it closes.
    @Test(arguments: [
        ("MainWindowController.swift", "windows", ".main"), ("HelpWindowController.swift", "windows", ".help"),
        ("SettingsWindowController.swift", "shared.windows", ".settings"),
        ("UpdateWindowController.swift", "windows", ".update"),
        ("FirstRunWindowController.swift", "windows", ".firstRun"),
    ])
    func `each window is counted`(file: String, count: String, window: String) throws {
        #expect(try Self.holds(["\(count).opened(\(window))"], in: file))
        #expect(try Self.holds([
            "func windowDidBecomeKey(_: Notification) {", "\(count).cameForward(\(window))",
        ], in: file))
        #expect(try Self.holds(["\(count).closed(\(window))"], in: file))
    }

    /// The Dock icon with only Settings open brings Settings forward and opens nothing. A window that is added gets a
    /// case here, since the compiler asks for one.
    @Test func `the app opened again brings forward what is open, and else opens the main window`() throws {
        #expect(try Self.holds([
            "func applicationShouldHandleReopen(_: NSApplication, hasVisibleWindows _: Bool) -> Bool {",
            "switch mainWindow?.windows.front {",
            "case .settings: settingsWindow?.show()",
            "case .help: helpWindow?.show()",
            "case .update: updateWindow?.show()",
            "case .firstRun: firstRunWindow?.show()",
            "case .main, nil: mainWindow?.show()",
            "}", "return false", "}",
        ], in: "AppDelegate.swift"))
    }
}

// MARK: The About panel (M6-18)

extension SettingsWindowSourceTests {
    /// The panel is the system's, which takes the line from the app's own `NSHumanReadableCopyright`. With no text of
    /// ours for it there is one place that says whose Sight is.
    @Test func `the About panel's copyright line is not written in the code`() throws {
        let code = try HoldWindowSourceTests.code("AboutPanel.swift")
        #expect(!code.contains { $0.localizedCaseInsensitiveContains("copyright") })
        #expect(code.filter { $0.contains("credits") } == [
            "options[.credits] = NSAttributedString(string: StatusItemText.demoModeNotice)",
        ])
        #expect(code.contains { $0.contains("orderFrontStandardAboutPanel(options:") })
    }
}
