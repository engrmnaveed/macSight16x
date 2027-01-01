// SPDX-License-Identifier: Apache-2.0

import Testing

// Reads: App

/// What a press in Settings can reach, from the models through the one owner of the record.
struct PrivacyAndDataSourceTests {
    // MARK: What the models act on

    @Test func `only the owner's two services stand behind the models`() throws {
        #expect(try SettingsWindowSourceTests
            .lines { $0.contains("RecordEraser") || $0.contains("BrowserListService") } == [
                "Live/LiveBrowsers.swift: final class LiveBrowsers: BrowserListService {",
                "Live/LiveRecord.swift: final class LiveRecord: RecordEraser {",
            ])
    }

    // MARK: What can reach the record

    /// A function of the app's own could erase the record with neither protocol, and a press could call it.
    @Test func `only the owner and its service know an erase and demo mode gets none`() throws {
        // The service reads the last date and joins the pipeline, vitals and store. The owner holds that one task.
        let record = "Live/LiveRecord.swift: "
        #expect(try SettingsWindowSourceTests.lines { $0.localizedCaseInsensitiveContains("erase") } == [
            record + "final class LiveRecord: RecordEraser {",
            record + "func erase() async -> EraseFailure? {",
            record + "let date = try? await store.flows.lastErased()",
            record + "func deleteRecord(using wiring: VitalsWiring) async -> EraseFailure? {",
            record +
                "private func deleteRecord(in store: LiveStore, using wiring: VitalsWiring) async -> EraseFailure? {",
            record + "try await wiring.erase {",
            record + "try await store.flows.eraseEverything(with: store.metrics)",
            record + "try await pipeline.erase(by: work, then: finish)",
            "Live/LiveWiring.swift: var deletion: Task<EraseFailure?, Never>?",
            "PrivacyAndDataSettings.swift: deleting: DeleteEverythingModel(eraser: nil), browsers: "
                + "BrowserListModel(demo: DemoBrowsers.list),",
            "RecordingPages.swift: let deleting = DeleteEverythingModel(eraser: record, browsers: browsers)",
        ])
    }

    private static func deletion(_ line: String) -> Bool {
        line.contains("deleteRecord") || line.contains("StoreFiles")
            || line.contains(/\.\s*(confirm|deleting)(?!\w)/)
    }

    @Test(arguments: [
        "func remove() async { _ = await owner.deleteRecord(using: wiring) }",
        "extension AppDelegate { func remove() { StoreFiles(of: url).delete() } }",
        "struct Another { let remove = StoreFiles(of: url).delete }",
        "func remove() { models.deleting.ask() }",
        "let again = row.confirm",
        "extension AppDelegate { func remove() { row.confirm() } }",
        "struct Other { func remove() { row.confirm () } }",
    ])
    func `extra entry points also count in a file of the live parts`(line: String) {
        #expect(Self.deletion(line))
    }

    @Test func `only the service asks to erase and only the uncalled uninstall parts remove the files`() throws {
        let live = "Live/LiveRecord.swift: "
        let settings = "PrivacyAndDataSettings.swift: "
        #expect(try SettingsWindowSourceTests.lines(where: Self.deletion) == [
            live + "let failure = await owner.deleteRecord(using: wiring)",
            live + "func deleteRecord(using wiring: VitalsWiring) async -> EraseFailure? {",
            live + "let failure = await deleteRecord(in: store, using: wiring)",
            live + "private func deleteRecord(in store: LiveStore, using wiring: VitalsWiring) "
                + "async -> EraseFailure? {",
            "Live/LiveReport.swift: guard !deleting else { return .deleting }",
            "Live/LiveWiring.swift: report.deleting = openingAfterDeletion",
            settings + "deleting: models.deleting, browsers: models.browsers, checks: checks,",
            settings + "question: models.deleting.settingsQuestion,",
            settings + "actions: PrivacyAndDataActions(deleting: models.deleting, browsers: models.browsers)",
            settings + "models.deleting.closed()",
            settings + "self.deleting = deleting",
            "RecordingPages.swift: clearing.deleting = true",
            "Uninstall/UninstallRun.swift: let link = url.flatMap { StoreFiles(of: $0).linkForFinder() }",
            "Uninstall/UninstallRun.swift: url.map { StoreFiles(of: $0).isWithinReach() } ?? false",
            "Uninstall/UninstallRun.swift: func deleteRecord() async -> UninstallRecordDeletion {",
            "Uninstall/UninstallRun.swift: switch await StoreFiles(of: url).delete() {",
        ])
    }

    @Test(arguments: [
        ("SightStore", [
            "Live/LiveBrowsers.swift", "Live/LiveLists.swift", "Live/LiveRecord.swift",
            "Live/LiveReport.swift", "Live/LiveWiring.swift",
            "Live/RealParts+Mac.swift", "Live/RealParts.swift", "Uninstall/UninstallRun.swift",
        ]),
        ("MetricsStore", ["Live/RealParts.swift"]),
        ("storeLocation(", ["Live/RealParts+Mac.swift"]),
        ("pplicationSupport", ["Live/RealParts+Mac.swift"]),
    ])
    func `only the recording parts know the store`(word: String, files: [String]) throws {
        #expect(try SettingsWindowSourceTests.files(with: word) == files)
    }

    /// A path written by hand leads to the record's files past the store and past `FileManager`, and there is no end to
    /// what can then empty, move or delete them. So this goes by the path and not by the act: whoever writes one starts
    /// from a folder of macOS's, from the home folder or from the top of the disk, or names the folders on the way.
    /// Here is every line of the app that does, including the home folder used for projects.
    @Test func `no file of the app has a path of its own to the record`() throws {
        // The recording parts use the home folder for projects and Application Support for the shared record.
        // UninstallSourceTests holds the two uninstall files out of the running app.
        #expect(try SettingsWindowSourceTests.files(with: "FileManager") == [
            "Live/RealParts+Mac.swift", "Uninstall/UninstallBundle.swift",
            "Uninstall/UninstallFiles.swift",
        ])
        let bundle = "Uninstall/UninstallBundle.swift: "
        let files = "Uninstall/UninstallFiles.swift: "
        let starts = ["directory", "library", "application support", "\"/", "\"~", "\"."]
        #expect(try SettingsWindowSourceTests.lines { line in
            starts.contains { line.localizedCaseInsensitiveContains($0) }
        } == [
            "Live/RealParts+Mac.swift: let folder = FileManager.default.homeDirectoryForCurrentUser",
            "Live/RealParts+Mac.swift: for: .applicationSupportDirectory, in: .userDomainMask, "
                + "appropriateFor: nil, create: false",
            bundle + "&relation, of: .trashDirectory, in: .userDomainMask, toItemAt: url",
            bundle + "self.url = parent.appending(component: url.lastPathComponent, directoryHint: .notDirectory)",
            bundle + #"let contents = url.appending(component: "Contents", directoryHint: .notDirectory)"#,
            bundle + #"let info = contents.appending(component: "Info.plist", directoryHint: .notDirectory)"#,
            files + "let library: URL",
            files + "let path = library.appending(path: item.pathInLibrary, directoryHint: .notDirectory).path",
            files + "var url = library",
            files + #"for component in item.pathInLibrary.split(separator: "/") {"#,
            files + "case .folder: url.append(component: String(component), directoryHint: .notDirectory)",
        ])
    }

    @Test func `one database opens and publishes the vitals history`() throws {
        #expect(try SettingsWindowSourceTests.lines { line in
            ["HistoryStore", "SightDatabase.open", "MetricsStore.open", "history.open", "storeSession:"]
                .contains { line.contains($0) }
        } == [
            "Live/RealParts.swift: return try await SightDatabase.open(at: url, onCloseFailure: "
                + "{ failed.withLock { $0 = true } })",
            "Live/RealParts.swift: history.open(store.metrics)",
        ])
    }

    // MARK: What a press does

    @Test func `both models exist before the owner starts and demo has no eraser`() throws {
        #expect(try SettingsWindowSourceTests.lines { line in
            ["DeleteEverythingModel(", "BrowserListModel(", "DemoBrowsers."].contains { line.contains($0) }
        } == [
            "PrivacyAndDataSettings.swift: deleting: DeleteEverythingModel(eraser: nil), browsers: "
                + "BrowserListModel(demo: DemoBrowsers.list),",
            "RecordingPages.swift: let browsers = BrowserListModel(service: list(owner))",
            "RecordingPages.swift: let deleting = DeleteEverythingModel(eraser: record, browsers: browsers)",
        ])
        #expect(try SettingsWindowSourceTests.holds([
            "privacy = day.map(PrivacyModels.init(day:)) ?? live",
        ], in: "SettingsWindowController.swift"))
        #expect(try SettingsWindowSourceTests.lines { $0.contains("DemoDay(") } == [
            "AppDelegate.swift: let day = demo.map { "
                + "DemoDay(session: $0, observer: DemoMode.observer(in: arguments)) }",
        ])
    }

    @Test func `the tab draws what the two models say, and a press in it does what they do`() throws {
        #expect(try SettingsWindowSourceTests.holds([
            "var body: some View {",
            "TimedContent(now: now) { time in",
            "PrivacyAndDataView(",
            "PrivacyAndDataPage(",
            "deleting: models.deleting, browsers: models.browsers, checks: checks,",
            "now: time, formatter: formatter",
            "),",
            "question: models.deleting.settingsQuestion,",
            "browsers: models.browsers.page(models.sentences),",
            "actions: PrivacyAndDataActions(deleting: models.deleting, browsers: models.browsers)",
            ")",
            "}",
            ".task {",
            "let active = NotificationCenter.default.notifications(named: NSApplication.didBecomeActiveNotification)",
            "await models.refresh()",
            "for await _ in active {",
            "await models.refresh()",
            "}",
            "}",
            ".onDisappear {",
            "models.hide?()",
            "models.deleting.closed()",
            "models.browsers.closed()",
            "}",
            "}",
            "}",
        ], in: "PrivacyAndDataSettings.swift"))
        #expect(try SettingsWindowSourceTests.holds([
            "case .privacyAndData:",
            "if let privacy {",
            "self.item(showing: PrivacyAndDataSettings(models: privacy, updates: updates, now: now))",
            "} else {",
            "self.item(showing: Text(RecordingNotice.notOpened.line))",
            "}",
            "}",
            "item?.label = tab.title",
            "item?.image = NSImage(systemSymbolName: tab.symbol, accessibilityDescription: nil)",
            "return item",
            "}",
        ], in: "SettingsWindowController.swift"))
        #expect(try SettingsWindowSourceTests.holds([
            "var body: some View {", "content.settingsTab(atMost: room.tabLimit)", "}", "}",
        ], in: "SettingsWindowController.swift"))
    }
}
