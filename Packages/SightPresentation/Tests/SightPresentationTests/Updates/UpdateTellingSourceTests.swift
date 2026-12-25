// SPDX-License-Identifier: Apache-2.0

import Foundation
import Testing

// Reads: App

/// Who in the app tells the updates what, as a closed list (docs/engineering/views.md §19.8).
///
/// The updater asks the network as soon as it is started for the first time, and one more line anywhere in the app
/// could start it with nobody told what a check sends. So whoever adds such a line comes past this list, and past the
/// rule that it holds (§19.1): the updater starts only after the person was told, or by their own press.
@Suite(.hangCeiling)
struct UpdateTellingSourceTests {
    private typealias App = SettingsWindowSourceTests

    /// Every line of the app that tells the updates something. The first run (M1-16) adds the one that says `told`.
    private static let telling = [
        "AppDelegate.swift: updates?.handle(.launched)",
        "AppDelegate.swift: async let updatesEnd = updatesHandle.updates?.stopUpdates(within: Self.stopLimit)",
        "GeneralSettings.swift: setAutomaticUpdates: { [updates] in updates?.handle(.turned(isAutomatic: $0)) },",
        "GeneralSettings.swift: pressUpdates: { [updates] in updates?.pressSettingsRow() }",
        "GlanceController.swift: updates?.press(.update)",
        "StatusItemController.swift: updates?.press(.update)",
        "UpdateCommands.swift: Button(line.text) { updates.press(.update) }",
        "UpdateWindowController.swift: updates.showedOffer()",
        "UpdateWindowController.swift: updates.handle(.closedWindow)",
        "UpdateWindowController.swift: UpdateWindowView(page) { [updates] in updates.press($0) }",
        "UpdateWindowController.swift: updates.showedOffer()",
    ]

    /// The names by which the updates can be told something, from their own sources, so that a new one counts at once:
    /// every event of the model, and what `AppUpdates` takes, in whichever file of its package that is written.
    /// `handle` is not among them: Glance has a function of that name too, and no event gets there without its own.
    private static func names() throws -> Set<String> {
        let sources = "Packages/SightPresentation/Sources"
        let events = try code(ProductSources.file(sources + "/SightPresentation/Updates/UpdateModel+Events.swift"))
            .drop { !$0.hasPrefix("enum Event") }.prefix { !$0.hasPrefix("enum Report") }
            .compactMap { $0.firstMatch(of: /^case (\w+)/)?.output.1 }
        let ways = try ProductSources.files(in: sources)
            .filter { $0.text.contains(/\b(?:class|extension) (?:\w+\.)?AppUpdates\b/) }
            .flatMap(code)
            .filter { !$0.hasPrefix("//") && !$0.contains("private ") }
            .compactMap { $0.firstMatch(of: /\bfunc (\w+)/)?.output.1 }
        try #require(events.contains("told") && ways.contains("press"))
        return Set((events + ways).map(String.init)).subtracting(["handle"])
    }

    private static func code(_ file: ProductSources.File) -> [String] {
        file.text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
    }

    @Test func `the app tells the updates this, and nothing else`() throws {
        let names = try Self.names()
        let found = try App.lines { line in
            // The menu bar item has a `press` of its own, which reads what pressed it and tells the updates nothing.
            line.replacing("Self.press(of:", with: "").matches(of: /\.(\w+)/)
                .contains { names.contains(String($0.output.1)) }
        }
        #expect(found == Self.telling)
    }

    /// `AppUpdates` asks for it only where this copy may be updated from inside.
    @Test func `the app makes the updater in one place`() throws {
        #expect(try App.lines { $0.contains("SparkleUpdater") } == [
            "AppUpdates+App.swift: makeService: { SparkleUpdater(storage: UserDefaults.standard) }",
        ])
    }
}
