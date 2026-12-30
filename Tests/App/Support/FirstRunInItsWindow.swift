// SPDX-License-Identifier: Apache-2.0

import AppKit
import SightPresentation
@testable import SightUI
import Testing

/// The first run as the app joins it to its window, over the sample day's vitals, a played updater and a played login
/// item. The window is made and never shown, and what is kept is kept in memory.
@MainActor
final class FirstRunInItsWindow {
    let model: FirstRunModel
    let controller: FirstRunWindowController
    let windows: OpenWindows
    let loginItem: PlayedLoginItem
    /// The updater, which notes what it is asked for.
    let updater = PlayedUpdater()
    private(set) var window: OnePressWindow?

    /// What was kept, by its name.
    var kept: [String: SettingValue] {
        storage.values
    }

    private let storage = InMemory()
    /// What the feed reads, and what is told of what it shows.
    private let app = GlanceOnTheSampleDay()
    private var time = ContinuousClock.now

    /// The first run at the first start of a copy that asks for updates, in Applications, whose live mode does what
    /// the screens say.
    init() throws {
        let hooks = Hooks()
        let updates = try AppUpdates.played(by: updater) {}
        let item = PlayedLoginItem()
        let row = LoginItemModel(service: item)
        let meter = MeterPicture(cpu: 1, memory: 2, network: 4, agents: 0)
        windows = OpenWindows { _ in }
        loginItem = item
        model = FirstRunModel(
            mode: .live, isTrueOfLiveMode: true, isInPlaceThatLasts: true, storage: storage, loginItem: row,
            updates: updates, feed: app.wiring.makeFirstRunFeed(board: app.board) { meter },
            acts: FirstRunModel.Acts(
                showWindow: { hooks.owner?.make() },
                closeWindow: { hooks.owner?.controller.close() },
                chooseUpdates: { updates.handle(.chosen(isAutomatic: $0)) },
                sayTold: { updates.handle(.told) }
            ),
            time: { hooks.owner?.time ?? .now }
        )
        controller = FirstRunWindowController(model: model, loginItem: row, windows: windows)
        hooks.owner = self
    }

    /// Leads what the model asks for to this object, which is made after it.
    private final class Hooks {
        weak var owner: FirstRunInItsWindow?
    }

    /// Makes the window where the app would show it.
    private func make() {
        window = controller.makeWindow()
        settle()
    }

    /// Lays the window out, and again for what was set while it was laid out.
    func settle() {
        for _ in 0 ..< 5 {
            window?.layoutIfNeeded()
            RunLoop.main.run(until: .now)
        }
    }

    /// Presses Return, once the screen was there long enough to be read, and says whether the window took it.
    @discardableResult
    func pressReturn(staysDown: Bool = false) throws -> Bool {
        time += .seconds(1)
        let window = try #require(window)
        let taken = try window.performKeyEquivalent(
            with: PressedKey.returnKey.event(staysDown: staysDown, in: window)
        )
        settle()
        return taken
    }

    /// The system's switches in the window, from the top.
    var switches: [NSSwitch] {
        var views = [window?.contentView].compactMap(\.self)
        var found: [NSSwitch] = []
        while let view = views.popLast() {
            found += [view as? NSSwitch].compactMap(\.self)
            views += view.subviews
        }
        return found.sorted { $0.convert($0.bounds, to: nil).maxY > $1.convert($1.bounds, to: nil).maxY }
    }
}

/// A login item that does as it is asked, and reaches no login item of the Mac.
@MainActor
final class PlayedLoginItem: LoginItemService {
    private(set) var isOn = false

    func read() async -> LoginItemReading {
        LoginItemReading(status: isOn ? .opensAtLogin : .off, isInPlaceThatLasts: true)
    }

    func turnOn() async {
        isOn = true
    }

    func turnOff() async {
        isOn = false
    }

    func openSystemSettings() {}
}

/// A place for settings that lasts as long as the test.
@MainActor
private final class InMemory: SettingsStorage {
    private(set) var values: [String: SettingValue] = [:]

    func setting(forKey key: String) -> SettingValue? {
        values[key]
    }

    func keep(_ value: SettingValue?, forKey key: String) {
        values[key] = value
    }
}
