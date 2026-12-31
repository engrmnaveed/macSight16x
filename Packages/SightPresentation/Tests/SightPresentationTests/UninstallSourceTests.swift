// SPDX-License-Identifier: Apache-2.0

import Foundation
import Testing

// Reads: App

/// Nothing in the app may reach an uninstall yet. As for the live run, check both ways round the boundary.
@Suite(.hangCeiling)
struct UninstallSourceTests {
    @Test func `only tests can make the uninstall parts`() throws {
        let files = try ProductSources.files(in: "App")
        let parts = files.filter { $0.path.hasPrefix("App/Uninstall/") }
        let scope = FileScope(parts.map(\.text))
        #expect(scope.reachedWithoutName == [])
        #expect(scope.types == [
            "UninstallBundle", "UninstallTrash", "SystemTrash", "UninstallFiles", "UninstallLogin", "UninstallUpdates",
        ])
        let names = scope.types.union([
            "UninstallParts", "Uninstaller", "AdvancedSettingsView", "UninstallPage", "UninstallRow",
            "UninstallPress", "UninstallContentView", "UninstallButtonStyle",
        ])
        let lines = try SettingsWindowSourceTests.lines { line in
            line.matches(of: /\w+/).contains { names.contains(String($0.output)) }
        }
        // The declarations and the two uses of the injected Trash are all there is, even inside the folder.
        #expect(lines == [
            "Uninstall/UninstallBundle.swift: protocol UninstallTrash: Sendable {",
            "Uninstall/UninstallBundle.swift: struct SystemTrash: UninstallTrash {",
            "Uninstall/UninstallBundle.swift: struct UninstallBundle: Sendable {",
            "Uninstall/UninstallBundle.swift: private let trash: any UninstallTrash",
            "Uninstall/UninstallBundle.swift: init(url: URL, home: URL, trash: any UninstallTrash) {",
            "Uninstall/UninstallFiles.swift: struct UninstallFiles: Sendable {",
            "Uninstall/UninstallServices.swift: struct UninstallLogin: Sendable {",
            "Uninstall/UninstallServices.swift: struct UninstallUpdates {",
        ])
    }
}
