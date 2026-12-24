// SPDX-License-Identifier: Apache-2.0

import Foundation
import Testing

/// Every sheet and dialog of Sight's, as a closed list (docs/engineering/views.md §17.4).
///
/// None of them keeps Sight from quitting (`SightWindow`), so none may hold anything that a quit would lose. Whoever
/// adds one comes past this list, and past the rule for a sheet that asks before something is done.
struct SheetSourceTests {
    /// What puts a sheet or a dialog up, in SwiftUI and in AppKit.
    private static let ways = [
        ".sheet(", ".alert(", ".confirmationDialog(", ".fileExporter(", ".fileImporter(", ".fileMover(",
        "NSAlert", "NSOpenPanel", "NSSavePanel", "beginSheet(", "beginCriticalSheet(", "runModal", "presentAsSheet(",
        "presentAsModalWindow(", "presentError(", "beginModalSession(",
    ]

    /// The notices, and the place where `SightWindow` lets a quit through. `UpdatePreviewContent.sheet` is a picture's.
    private static let sheets = [
        "App/SightWindow.swift: override func beginSheet(",
        "App/SightWindow.swift: super.beginSheet(sheetWindow, completionHandler: handler)",
        "Packages/SightUI/Sources/SightUI/Settings/GeneralSettingsView.swift: .sheet(isPresented: $showsNotices) {",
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
}
