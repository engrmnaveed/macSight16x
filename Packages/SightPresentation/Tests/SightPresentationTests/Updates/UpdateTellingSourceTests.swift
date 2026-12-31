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

    /// Every line of the app that tells the updates something. The first two are the first run's (M1-16): its switch,
    /// which is stored and starts nothing, and that the person was told, by "Done" on the last screen or at a start
    /// after that (`FirstRunModelTests`).
    private static let telling = [
        "AppDelegate.swift: chooseUpdates: { [weak updates] in updates?.handle(.chosen(isAutomatic: $0)) },",
        "AppDelegate.swift: sayTold: { [weak updates] in updates?.handle(.told) }",
        "AppDelegate.swift: async let updatesEnd = updatesHandle.updates?.stopUpdates(within: Self.stopLimit)",
        "GeneralSettings.swift: setAutomaticUpdates: { [updates] in updates?.handle(.turned(isAutomatic: $0)) },",
        "GeneralSettings.swift: pressUpdates: { [updates] in updates?.pressSettingsRow() }",
        "GlanceController.swift: updates?.press(.update)",
        "StatusItemController.swift: updates?.press(.update)",
        "Uninstall/UninstallRun.swift: guard await actions.updates.stopUpdates(within: limit), "
            + "!Task.isCancelled else { return false }",
        "Uninstall/UninstallRun.swift: actions.updates.resumeUpdates()",
        "Uninstall/UninstallServices.swift: await updates?.stopUpdates(within: limit) ?? true",
        "Uninstall/UninstallServices.swift: updates?.resumeUpdates()",
        "UpdateCommands.swift: Button(line.text) { updates.press(.update) }",
        "UpdateWindowController.swift: updates.showedOffer()",
        "UpdateWindowController.swift: updates.handle(.closedWindow)",
        "UpdateWindowController.swift: UpdateWindowView(page) { [updates] in updates.press($0) }",
        "UpdateWindowController.swift: updates.showedOffer()",
    ]

    /// What `AppUpdates` takes beside the events, by name, from its own sources, so that a new one counts at once in
    /// whichever file of its package it is written. The events have one way in, `handle`, which `isTold` looks for.
    private static func ways() throws -> Set<String> {
        let ways = try ProductSources.files(in: "Packages/SightPresentation/Sources")
            .filter { $0.text.contains(/\b(?:class|extension) (?:\w+\.)?AppUpdates\b/) }
            .flatMap { $0.text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) } }
            .filter { !$0.hasPrefix("//") && !$0.contains("private ") }
            .compactMap { $0.firstMatch(of: /\bfunc (\w+)/)?.output.1 }
        try #require(ways.contains("press") && ways.contains("handle"))
        return Set(ways.map(String.init)).subtracting(["handle"])
    }

    /// Whether a line of the app, after its file's name, tells the updates something: it asks for one of the ways, it
    /// calls or hands on `handle`, or it names the model, without which no event can be kept or passed along.
    ///
    /// An event's own name counts for nothing: others have a "stopped" too, and none gets anywhere without `handle`.
    private static func isTold(by line: String, _ ways: Set<String>) -> Bool {
        // The menu bar item has a `press` of its own, which reads what pressed it and tells the updates nothing.
        let names = line.replacing("Self.press(of:", with: "").matches(of: /\.(\w+)/).map { String($0.output.1) }
        // "Simple", or a name with a point and another name after it is all one word.
        let handles = line.matches(of: /([\w?!.\])]*)\bhandle\b([(:.]?)/.wordBoundaryKind(.simple))
        return !ways.isDisjoint(with: names) || line.contains(/\bUpdateModel\b/.wordBoundaryKind(.simple))
            || handles.contains { !isAnothers(line, before: String($0.output.1), after: String($0.output.2)) }
    }

    /// Whether `handle` is something else's on a line, by what stands before and after it. What is not known here is
    /// taken for the updates'.
    private static func isAnothers(_ line: String, before: String, after: String) -> Bool {
        switch after {
        // What holds the main window, or the updates, for the menus: a label, a property, and what is asked of it.
        case ":", ".": before.isEmpty
        // Glance's own function, which takes an event of its toggle.
        case "(": line.hasPrefix("GlanceController.swift: ") && ["", "self.", "self?.", "toggle."].contains(before)
        default: line == "MainWindowController.swift: self.handle = handle"
        }
    }

    @Test func `the app tells the updates this, and nothing else`() throws {
        let ways = try Self.ways()
        #expect(try App.lines { _ in true }.filter { Self.isTold(by: $0, ways) } == Self.telling)
    }

    @Test(arguments: [
        "AppDelegate.swift: updates?.handle(.stopped)",
        "AppDelegate.swift: updatesHandle.updates?.handle(.told)",
        "AppDelegate.swift: windowsShare.updates!.handle(event)",
        "AppUpdates+App.swift: handle(.launched)",
        "AppUpdates+App.swift: self.handle(.launched)",
        "GlanceController.swift: updates?.handle(.pressedUpdate)",
        "GlanceController.swift: self?.updates?.handle(event)",
        "UpdateCommands.swift: handle.updates?.handle(.resumed)",
        "Uninstall.swift: end(updates.handle)",
        "Uninstall.swift: let tell = updates?.handle",
        "Uninstall.swift: let event: UpdateModel.Event = .stopped",
        "Uninstall.swift: await updates?.stopUpdates(within: limit)",
        "Uninstall.swift: updates?.resumeUpdates()",
    ])
    func `a line that tells the updates something is found`(line: String) throws {
        #expect(try Self.isTold(by: line, Self.ways()))
    }

    /// The removal of Sight has a step of the same name as an event, and so may anything else.
    @Test(arguments: [
        "Uninstall.swift: guard stop == UninstallStop.stopped else { return }",
        "Uninstall.swift: case .stopped: await wiring.stop(.uninstallKeepingRecord)",
        "GlanceController.swift: self?.handle(.itemClicked)",
        "UpdateCommands.swift: if let updates = handle.updates, let line = updates.model.menuLine {",
        "SightApp.swift: UpdateCommands(handle: appDelegate.updatesHandle)",
    ])
    func `a line that only has a name in common is not`(line: String) throws {
        #expect(try !Self.isTold(by: line, Self.ways()))
    }

    /// `AppUpdates` asks for it only where this copy may be updated from inside.
    @Test func `the app makes the updater in one place`() throws {
        #expect(try App.lines { $0.contains("SparkleUpdater") } == [
            "AppUpdates+App.swift: makeService: { SparkleUpdater(storage: UserDefaults.standard) }",
        ])
    }
}
