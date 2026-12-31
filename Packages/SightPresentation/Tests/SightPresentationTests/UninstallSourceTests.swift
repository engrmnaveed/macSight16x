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
            "UninstallRun", "UninstallActions",
        ])
        let names = scope.types.union([
            "UninstallParts", "Uninstaller", "AdvancedSettingsView", "UninstallPage", "UninstallRow",
            "UninstallPress", "UninstallContentView", "UninstallButtonStyle",
        ])
        let lines = try SettingsWindowSourceTests.lines { line in
            line.matches(of: /\w+/).contains { names.contains(String($0.output)) }
        }
        // Only injected parts can name one another. No caller outside the dormant folder.
        #expect(lines == [
            "Uninstall/UninstallBundle.swift: protocol UninstallTrash: Sendable {",
            "Uninstall/UninstallBundle.swift: struct SystemTrash: UninstallTrash {",
            "Uninstall/UninstallBundle.swift: struct UninstallBundle: Sendable {",
            "Uninstall/UninstallBundle.swift: private let trash: any UninstallTrash",
            "Uninstall/UninstallBundle.swift: init(url: URL, home: URL, trash: any UninstallTrash) {",
            "Uninstall/UninstallFiles.swift: struct UninstallFiles: Sendable {",
            "Uninstall/UninstallRun.swift: struct UninstallActions {",
            "Uninstall/UninstallRun.swift: let bundle: UninstallBundle",
            "Uninstall/UninstallRun.swift: let files: UninstallFiles",
            "Uninstall/UninstallRun.swift: let login: UninstallLogin",
            "Uninstall/UninstallRun.swift: let updates: UninstallUpdates",
            "Uninstall/UninstallRun.swift: let noticeAction: @MainActor (UninstallPress) -> Void",
            "Uninstall/UninstallRun.swift: final class UninstallRun: UninstallParts {",
            "Uninstall/UninstallRun.swift: private let actions: UninstallActions",
            "Uninstall/UninstallRun.swift: init(_ owner: LiveWiring<RealParts>, actions: UninstallActions) async {",
            "Uninstall/UninstallRun.swift: let end = clock.elapsed() + min(limit, Uninstaller.stopLimit)",
            "Uninstall/UninstallRun.swift: let page = UninstallPage<UninstallPress>(notice)",
            "Uninstall/UninstallRun.swift: let host = NSHostingController(rootView: "
                + "UninstallContentView(page, press: actions.noticeAction))",
            "Uninstall/UninstallServices.swift: struct UninstallLogin: Sendable {",
            "Uninstall/UninstallServices.swift: struct UninstallUpdates {",
        ])
    }
}
