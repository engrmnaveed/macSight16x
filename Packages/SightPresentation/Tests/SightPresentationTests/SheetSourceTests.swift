// SPDX-License-Identifier: Apache-2.0

import Foundation
import Testing

/// Every sheet and dialog of Sight's, as a closed list (docs/engineering/views.md §17.4).
///
/// None of them keeps Sight from quitting (`SightWindow`), so none may hold anything that a quit would lose. Whoever
/// adds one comes past this list, and past the rule for a sheet that asks before something is done.
@Suite(.hangCeiling)
struct SheetSourceTests {
    /// What puts a sheet or a dialog up, in SwiftUI and in AppKit.
    private static let ways = [
        ".sheet(", ".alert(", ".confirmationDialog(", ".fileExporter(", ".fileImporter(", ".fileMover(",
        "NSAlert", "NSOpenPanel", "NSSavePanel", "beginSheet(", "beginCriticalSheet(", "runModal", "presentAsSheet(",
        "presentAsModalWindow(", "presentError(", "beginModalSession(",
    ]

    /// The place where `SightWindow` lets a quit through, the notices, the list of browsers with its two questions, and
    /// the question before everything is deleted. `UpdatePreviewContent.sheet` is a picture's.
    private static let sheets = [
        // The uncalled browser service attaches one app picker to the list and drops its choice on close.
        "App/Live/LiveBrowsers.swift: @ObservationIgnored private var panel: NSOpenPanel?",
        "App/Live/LiveBrowsers.swift: let picker = NSOpenPanel()",
        "App/SightWindow.swift: override func beginSheet(",
        "App/SightWindow.swift: super.beginSheet(sheetWindow, completionHandler: handler)",
        "Packages/SightUI/Sources/SightUI/Settings/AdvancedSettingsView.swift: .sheet(isPresented: presented) {",
        "Packages/SightUI/Sources/SightUI/Settings/GeneralSettingsView.swift: .sheet(isPresented: $showsNotices) {",
        "Packages/SightUI/Sources/SightUI/Settings/PrivacyAndDataView.swift: "
            + ".sheet(isPresented: $showsBrowsers, onDismiss: actions.browsers.closed) {",
        "Packages/SightUI/Sources/SightUI/Settings/PrivacyAndDataView.swift: .sheet(item: asked) { question in",
    ]

    @Test func `these are all of Sight's sheets, and no dialog stops the whole app`() throws {
        let found = try ProductSources.files(in: "App", "Packages/SightUI/Sources").flatMap { file in
            file.text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { line in !line.hasPrefix("//") && Self.ways.contains { line.contains($0) } }
                .filter { !$0.contains("UpdatePreviewContent.sheet(") }
                .map { "\(file.path): \($0)" }
        }
        #expect(found == Self.sheets)
    }

    // MARK: A sheet that asks

    /// The files of the sheets that ask before something is done.
    private static let asking = [
        "SettingsQuestionView.swift", "PrivacyAndDataView.swift", "BrowserListView.swift", "AdvancedSettingsView.swift",
    ]

    /// SettingsCancelAnswer moves keyboard focus to Cancel a tenth of a second after the button appears.
    /// This task ends with the sheet. It does none of the work an answer begins.
    private static let cancelFocus = [
        "            .task {",
        "                guard startsFocused else { return }",
        "                try? await Task.sleep(for: .milliseconds(100))",
        "                isFocused = true",
        "            }",
    ].joined(separator: "\n")

    /// Its view only tells the app which answer was given. So a quit while it stands leaves nothing begun, and what an
    /// answer begins is never the sheet's own, to end with it: `DeleteEverythingModelTests` and `BrowserListModelTests`
    /// hold both of the models.
    @Test(arguments: asking)
    func `a sheet that asks begins nothing itself`(name: String) throws {
        let source = try ProductSources.file("Packages/SightUI/Sources/SightUI/Settings/\(name)").text
        let parts = source.components(separatedBy: "\n\(Self.cancelFocus)\n")
        let expected = name == "SettingsQuestionView.swift" ? 1 : 0
        try #require(parts.count - 1 == expected, "\(name) must have \(expected) Cancel focus tasks")
        let code = parts.joined(separator: "\n")
            .split(separator: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .joined(separator: "\n")
        #expect(code.contains("cancel"), "the file asks nothing")
        for work in ["Task {", "Task.", ".task", "await ", "async ", "Dispatch"] {
            #expect(!code.contains(work), "\(name) has \(work)")
        }
    }

    /// `SightWindow` takes it from every sheet to keep Sight open. Nobody gives it back, and no sheet refuses to close.
    @Test func `no sheet counts on keeping Sight open`() throws {
        let keeping = try ProductSources.files(in: "App", "Packages/SightUI/Sources").filter { file in
            file.text.split(separator: "\n").contains { line in
                !line.trimmingCharacters(in: .whitespaces).hasPrefix("//")
                    && ["preventsApplicationTerminationWhenModal", "interactiveDismissDisabled"]
                    .contains { line.contains($0) }
            }
        }
        #expect(keeping.map(\.path) == ["App/SightWindow.swift"])
    }
}
