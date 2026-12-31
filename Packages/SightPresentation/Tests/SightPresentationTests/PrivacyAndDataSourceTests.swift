// SPDX-License-Identifier: Apache-2.0

import Testing

// Reads: App

/// How the app joins the Privacy and data tab, read from its sources (docs/engineering/views.md §20.7). It is demo
/// mode's alone. Nothing in the app can erase the record, and the tab has no way to change the list of browsers.
///
/// That is held from three sides, since each alone has a way round it: what the models act on, what in the app can
/// reach the record at all, and what a press in the tab does. Whoever brings the first real erase to the app, with
/// "Delete everything" in live mode, changes these tests with it, and that is what they are for. They find the
/// spellings they look for: review holds the rest.
struct PrivacyAndDataSourceTests {
    // MARK: What the models act on

    /// Only the two dormant services conform. LiveWiringSourceTests excludes callers outside App/Live.
    @Test func `only the uncalled parts stand behind the two models`() throws {
        #expect(try SettingsWindowSourceTests
            .lines { $0.contains("RecordEraser") || $0.contains("BrowserListService") } == [
                "Live/LiveBrowsers.swift: final class LiveBrowsers: BrowserListService {",
                "Live/LiveRecord.swift: final class LiveRecord: RecordEraser {",
            ])
    }

    // MARK: What can reach the record

    /// A function of the app's own could erase the record with neither protocol, and a press could call it.
    @Test func `only the uncalled owner and its service know an erase and demo mode gets none`() throws {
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
            "PrivacyAndDataSettings.swift: let deleting = DeleteEverythingModel(eraser: nil)",
        ])
    }

    /// The record can go without that word too: the store deletes its files for the uninstall (`StoreFiles.delete()`),
    /// and whoever knows where they are can. Only HistoryStore opens it today. LiveWiringSourceTests keeps the
    /// recording parts out of reach. They use the store for browser lists, day readers, opening errors and the
    /// shared database. The two uncalled services use it for clearing status and deletion. Only the assembly
    /// needs its location.
    @Test(arguments: [
        ("SightStore", [
            "HistoryStore.swift", "Live/LiveBrowsers.swift", "Live/LiveLists.swift", "Live/LiveRecord.swift",
            "Live/LiveReport.swift", "Live/LiveWiring.swift",
            "Live/RealParts+Mac.swift", "Live/RealParts.swift",
        ]),
        ("MetricsStore", ["HistoryStore.swift", "Live/RealParts.swift"]),
        ("storeLocation(", ["HistoryStore.swift", "Live/RealParts+Mac.swift"]),
        ("pplicationSupport", ["HistoryStore.swift", "Live/RealParts+Mac.swift"]),
    ])
    func `only history and the uncalled recording parts know the store`(word: String, files: [String]) throws {
        #expect(try SettingsWindowSourceTests.files(with: word) == files)
    }

    /// A path written by hand leads to the record's files past the store and past `FileManager`, and there is no end to
    /// what can then empty, move or delete them. So this goes by the path and not by the act: whoever writes one starts
    /// from a folder of macOS's, from the home folder or from the top of the disk, or names the folders on the way.
    /// Here is every line of the app that does, and the second only says that there is no such folder.
    @Test func `no file of the app has a path of its own to the record`() throws {
        // The recording parts use the home folder for projects and Application Support for the shared record.
        // UninstallSourceTests holds the two uninstall files out of the running app.
        #expect(try SettingsWindowSourceTests.files(with: "FileManager") == [
            "HistoryStore.swift", "Live/RealParts+Mac.swift", "Uninstall/UninstallBundle.swift",
            "Uninstall/UninstallFiles.swift",
        ])
        let bundle = "Uninstall/UninstallBundle.swift: "
        let files = "Uninstall/UninstallFiles.swift: "
        let starts = ["directory", "library", "application support", "\"/", "\"~", "\"."]
        #expect(try SettingsWindowSourceTests.lines { line in
            starts.contains { line.localizedCaseInsensitiveContains($0) }
        } == [
            "HistoryStore.swift: for: .applicationSupportDirectory,",
            #"HistoryStore.swift: log.error("No Application Support folder: running without history")"#,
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

    /// HistoryStore has one function, which one line of the app hands to the vitals' wiring. It opens the store, has it
    /// follow the sampler and closes it: here is every line of it with a store, a file or a function in it.
    @Test func `that file keeps a record and takes nothing from it`() throws {
        #expect(try SettingsWindowSourceTests.lines { $0.contains("HistoryStore") } == [
            "AppDelegate.swift: demo: demo.map(Self.vitals), storeSession: HistoryStore.session(reading:publishing:)",
            "HistoryStore.swift: enum HistoryStore {",
        ])
        let code = try HoldWindowSourceTests.code("HistoryStore.swift")
        let meant = code.filter { line in
            ["store", "file", "func "].contains { line.localizedCaseInsensitiveContains($0) }
        }
        #expect(meant == [
            "import SightStore",
            "enum HistoryStore {",
            "static func session(reading provider: any VitalsProvider, "
                + "publishing history: VitalsHistoryHandle) async {",
            "folder = try FileManager.default.url(",
            "let store: MetricsStore",
            "store = try await MetricsStore.open(at: VitalsWiring.storeLocation(inApplicationSupport: folder))",
            #"log.error("The history store did not open (\(error, privacy: .public)): running without history")"#,
            "history.open(store)",
            "await store.run(reading: provider)",
            "await store.close()",
        ])
    }

    // MARK: What a press does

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

    /// The sheets' answers and what the page says are the models' own, and what demo mode says of the checks. The whole
    /// of the view stands here, to its last line, and so does all that the window puts around it: a press that the app
    /// adds to the tab, past the models, is a line that is not here.
    @Test func `the tab draws what the two models say, and a press in it does what they do`() throws {
        #expect(try SettingsWindowSourceTests.holds([
            "var body: some View {",
            "TimedContent(now: now) { time in",
            "PrivacyAndDataView(",
            "PrivacyAndDataPage(",
            "deleting: demo.deleting, browsers: demo.browsers, checks: .demoMode, now: time, formatter: formatter",
            "),",
            "question: demo.deleting.settingsQuestion,",
            "browsers: demo.browsers.page(demo.day.context.sentences),",
            "actions: PrivacyAndDataActions(deleting: demo.deleting, browsers: demo.browsers)",
            ")",
            "}",
            "}",
            "}",
        ], in: "PrivacyAndDataSettings.swift"))
        #expect(try SettingsWindowSourceTests.holds([
            "case .privacyAndData:",
            "demo.map { self.item(showing: PrivacyAndDataSettings(demo: $0, now: now)) }",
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
