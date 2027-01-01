// SPDX-License-Identifier: Apache-2.0

import Observation
import SightExplain
import SightUI

/// Joins the first run's rules with its window, the settings and the updates (docs/engineering/views.md §18.5): it
/// finds out what is known at a start, takes what happens to the window, and has each action of `FirstRunFlow` carried
/// out, in its order.
///
/// It decides nothing about when the window opens or when the updater may start: the flow does. What is its own is that
/// "Done" is not taken from someone who cannot have read the last screen yet.
///
/// **It holds no choice.** Both switches of the last screen are the ones that Settings has, over the same two values:
/// what macOS says of the login item, and what the updates keep of automatic checks. Each is stored as it is turned, so
/// the two windows never say two things, and nothing is lost however the first run ends.
@MainActor
@Observable
public final class FirstRunModel {
    /// What the app does itself when the first run asks for it.
    public struct Acts {
        let showWindow: @MainActor () -> Void
        let closeWindow: @MainActor () -> Void
        let chooseUpdates: @MainActor (Bool) -> Void
        let sayTold: @MainActor () -> Void

        /// Names what opens the window, what closes it, what has the updates store whether Sight checks by itself, and
        /// what tells them that the person has been told what a check sends.
        public init(
            showWindow: @escaping @MainActor () -> Void, closeWindow: @escaping @MainActor () -> Void,
            chooseUpdates: @escaping @MainActor (Bool) -> Void, sayTold: @escaping @MainActor () -> Void
        ) {
            self.showWindow = showWindow
            self.closeWindow = closeWindow
            self.chooseUpdates = chooseUpdates
            self.sayTold = sayTold
        }
    }

    /// The screen that the window draws, or `nil` before there is one. A window that is closing keeps its last.
    public private(set) var page: FirstRunPage?

    /// What two of the screens show of this Mac.
    public let feed: FirstRunFeed

    @ObservationIgnored private var flow: FirstRunFlow?
    @ObservationIgnored private var isSeen = false
    /// When the last screen came.
    @ObservationIgnored private var lastScreenAt: ContinuousClock.Instant?

    @ObservationIgnored private let mode: FirstRunStart.Mode
    @ObservationIgnored private let ready: @MainActor () async -> Bool
    @ObservationIgnored private var began = false
    @ObservationIgnored private var closed = false
    @ObservationIgnored private let isInPlaceThatLasts: Bool
    @ObservationIgnored private let storage: (any SettingsStorage)?
    @ObservationIgnored private let loginItem: LoginItemModel
    @ObservationIgnored private let updates: AppUpdates?
    @ObservationIgnored private let acts: Acts
    @ObservationIgnored private let time: @MainActor () -> ContinuousClock.Instant

    /// Whether live mode does what the screens say of it. The first one sends a person to a tab of Settings to delete
    /// Sight's record. Live mode has that tab from the day it keeps a record that can be deleted there (M6-16).
    public static var isTrueOfLiveMode: Bool {
        SettingsTab.shown(isDemo: false).contains(.privacyAndData)
    }

    /// Makes the first run of one run of the app, and reads nothing.
    ///
    /// - Parameters:
    ///   - mode: What Sight runs on.
    ///   - ready: Waits for live mode to do what the screens say. Demo mode never asks.
    ///   - isInPlaceThatLasts: Whether Sight runs from a place that lasts.
    ///   - storage: Where it is kept that the first run is done, or `nil` in demo mode, which keeps nothing.
    ///   - loginItem: The row for opening at login, which Settings has too.
    ///   - updates: The updates of this run, or `nil` for an app that has none.
    ///   - feed: What two of the screens show of this Mac.
    ///   - acts: What the app does itself.
    ///   - time: The time, for how long the last screen was there.
    public init(
        mode: FirstRunStart.Mode, ready: @escaping @MainActor () async -> Bool, isInPlaceThatLasts: Bool,
        storage: (any SettingsStorage)?, loginItem: LoginItemModel, updates: AppUpdates?, feed: FirstRunFeed,
        acts: Acts, time: @escaping @MainActor () -> ContinuousClock.Instant = { .now }
    ) {
        self.mode = mode
        self.ready = ready
        self.isInPlaceThatLasts = isInPlaceThatLasts
        self.storage = storage
        self.loginItem = loginItem
        self.updates = updates
        self.feed = feed
        self.acts = acts
        self.time = time
    }

    // MARK: - The start

    /// Finds out what is known at this start, and does what follows: opens the window, or tells the updates that the
    /// person was told before. The app calls it once, when everything else stands.
    public func begin() async {
        guard !began, !closed else { return }
        began = true
        let isLive = mode == .live
        let start = await start(isTrueOfLiveMode: isLive)
        guard !closed, !Task.isCancelled else { return }
        let flow = FirstRunFlow(start)
        // Only the window needs an open record. Updates must hear of an earlier Done even if it never opens.
        if isLive, flow.page != nil {
            guard await ready(), !closed, !Task.isCancelled else { return }
        }
        self.flow = flow
        page = flow.page
        flow.actionsAtStart.forEach(carryOut)
        if page != nil {
            acts.showWindow()
        }
    }

    /// What is known. macOS is asked whether Sight opens at login only where that decides something: not in demo mode,
    /// and not once anything was kept of the first run.
    ///
    /// Where another look at the login item begins meanwhile, as when Settings opens in the same moment, this one gets
    /// no answer and takes it for off. The first run then opens for someone who need not see it, and no harm is done.
    private func start(isTrueOfLiveMode: Bool) async -> FirstRunStart {
        let isAsked = mode == .live && isTrueOfLiveMode
        let kept = isAsked ? storage.flatMap(Self.kept) : nil
        let known = { [mode, isTrueOfLiveMode, isInPlaceThatLasts, updates] (opensAtLogin: Bool) in
            FirstRunStart(
                mode: mode, isTrueOfLiveMode: isTrueOfLiveMode, kept: kept, opensAtLogin: opensAtLogin,
                isInPlaceThatLasts: isInPlaceThatLasts,
                asksForUpdates: updates?.model.setup.hasAddressAndKey ?? false
            )
        }
        guard isAsked, kept == nil else { return known(false) }
        await loginItem.refresh()
        return known(loginItem.row.isOn)
    }

    private static func kept(in storage: any SettingsStorage) -> Int? {
        guard case let .number(number) = storage.setting(forKey: FirstRunFlow.key) else { return nil }
        return number
    }

    // MARK: - The window

    /// The button that goes on was pressed.
    ///
    /// On the last screen it is taken once that was there for half a second, as an update's button is
    /// (`UpdateModel.armsAfter`). The button stands where the one of the screen before stood, so the second click of a
    /// double-click would else be "Done", and Sight would ask for updates with nobody told what a check sends.
    public func goOn() {
        let isTooSoon = lastScreenAt.map { time() - $0 < .seconds(UpdateModel.armsAfter) } ?? false
        guard !isTooSoon else { return }
        handle(.forward)
    }

    /// "Back" was pressed.
    public func goBack() {
        handle(.back)
    }

    /// The window closed, whatever closed it: "Done", the person in another way, or AppKit as the app quits. It means
    /// nothing by itself, on any screen.
    public func windowClosed() {
        closed = true
        handle(.closed)
    }

    /// Takes whether the window can be seen: open, not covered or minimized, and nothing of Sight's out of sight.
    public func setSeen(_ isSeen: Bool) {
        self.isSeen = isSeen
        feed.show(isSeen ? flow?.screen : nil)
    }

    private func handle(_ event: FirstRunFlow.Event) {
        guard var flow else { return }
        let before = flow.screen
        let actions = flow.handle(event)
        self.flow = flow
        if flow.screen != before {
            lastScreenAt = flow.screen.map { $0.next == nil } == true ? time() : nil
            page = flow.page ?? page
            setSeen(isSeen && flow.screen != nil)
        }
        actions.forEach(carryOut)
    }

    private func carryOut(_ action: FirstRunFlow.Action) {
        switch action {
        case .closeWindow: acts.closeWindow()
        case let .keep(number): storage?.keep(.number(number), forKey: FirstRunFlow.key)
        case .startUpdater: acts.sayTold()
        }
    }

    // MARK: - The choices

    /// The switch for updates on the last screen, which is Settings' own, or `nil` for a copy that has none.
    public var updateSwitch: UpdateSettings.Switch? {
        updates?.model.automaticSwitch
    }

    /// Takes the switch for updates. The updates store it at once, and start nothing for it.
    public func setAutomaticUpdates(_ isAutomatic: Bool) {
        acts.chooseUpdates(isAutomatic)
    }
}
