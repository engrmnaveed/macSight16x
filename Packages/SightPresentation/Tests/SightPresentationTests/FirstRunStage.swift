// SPDX-License-Identifier: Apache-2.0

import SightExplain
@testable import SightPresentation
import Testing

/// One Mac, with what stays there from one start of Sight to the next: what was kept of the first run, the login item,
/// and the updater's own setting.
@MainActor
final class FirstRunMac: SettingsStorage {
    let login: ScriptedLoginItem
    private(set) var kept: SettingValue?
    private(set) var reads = 0
    var isAutomatic: Bool
    var onKeep: ((Int) -> Void)?

    init(kept: SettingValue? = nil, login status: LoginItemStatus = .off, isAutomatic: Bool = true) {
        self.kept = kept
        login = ScriptedLoginItem(status)
        self.isAutomatic = isAutomatic
    }

    func setting(forKey key: String) -> SettingValue? {
        reads += 1
        return key == FirstRunFlow.key ? kept : nil
    }

    func keep(_ value: SettingValue?, forKey key: String) {
        guard key == FirstRunFlow.key, case let .number(number) = value else {
            Issue.record("\(key) was kept as \(String(describing: value))")
            return
        }
        kept = value
        onKeep?(number)
    }
}

/// One start of Sight on a Mac, with a made-up updater. Its window tells the first run that it closed, as the app's
/// does.
@MainActor
final class FirstRunStage {
    /// What the first run did, in order.
    enum Did: Equatable {
        case showWindow, closeWindow, sayTold
        case keep(Int)
    }

    let mac: FirstRunMac
    let updater: ScriptedUpdater
    let updates: AppUpdates
    let loginItem: LoginItemModel
    let feed = FirstRunFeedTests.Stage()
    private(set) var did: [Did] = []
    private(set) var model: FirstRunModel?
    private var time = ContinuousClock.now

    init(
        on mac: FirstRunMac = FirstRunMac(), _ mode: FirstRunStart.Mode = .live, isTrue: Bool = true,
        lasts: Bool = true, setup: UpdateSetup = UpdateFixtures.setup(), ready: (@MainActor () async -> Bool)? = nil
    ) {
        let updater = ScriptedUpdater(isAutomatic: mac.isAutomatic)
        let isLive = mode == .live
        self.mac = mac
        self.updater = updater
        updates = AppUpdates(
            setup: setup, isTold: false, answers: UpdateAnswerStore(storage: ScriptedStorage()),
            acts: .init(showWindow: {}, closeWindow: {}, openDownloadPage: {}, sayAnswer: {}),
            now: { UpdateFixtures.now }, makeService: { updater }
        )
        loginItem = LoginItemModel(service: isLive ? mac.login : nil)
        model = FirstRunModel(
            mode: mode, ready: ready ?? { isTrue }, isInPlaceThatLasts: lasts, storage: isLive ? mac : nil,
            loginItem: loginItem, updates: updates, feed: feed.feed,
            acts: FirstRunModel.Acts(
                showWindow: { [unowned self] in did.append(.showWindow) },
                closeWindow: { [unowned self] in
                    did.append(.closeWindow)
                    model?.windowClosed()
                },
                chooseUpdates: { [unowned self] in updates.handle(.chosen(isAutomatic: $0)) },
                sayTold: { [unowned self] in
                    did.append(.sayTold)
                    updates.handle(.told)
                }
            ),
            time: { [unowned self] in time }
        )
        mac.onKeep = { [weak self] in self?.did.append(.keep($0)) }
    }

    /// Goes on so many times, each once the screen was read.
    func goOn(_ times: Int = 1) {
        for _ in 0 ..< times {
            time += .seconds(1)
            model?.goOn()
        }
    }

    /// So much time passes.
    func wait(_ duration: Duration) {
        time += duration
    }

    /// Sight quits, as macOS has it: the app ends its updates, and then AppKit closes every window that is open.
    func quit() {
        updates.handle(.stopped)
        model?.windowClosed()
        end()
    }

    /// Sight is gone. What the updater stored stays.
    func end() {
        mac.isAutomatic = updater.isAutomatic
    }
}
