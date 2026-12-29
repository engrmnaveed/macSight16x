// SPDX-License-Identifier: Apache-2.0

import SightExplain
@testable import SightPresentation
@testable import SightUI
import Testing

/// What joins the first run's rules with its window, the settings and the updates (docs/engineering/views.md §18.5).
/// When the window opens and when the updater may start is `FirstRunFlowTests`'.
@Suite(.hangCeiling)
@MainActor
struct FirstRunModelTests {
    /// What the first run did, in order.
    enum Did: Equatable {
        case showWindow, closeWindow
        case keep(Int)
        case tellUpdates(Bool)
    }

    /// A first run over made-up settings, a made-up login item and a made-up updater. Its window tells it that it
    /// closed, as the app's does.
    @MainActor
    final class Stage {
        let storage: ScriptedStorage
        let login: ScriptedLoginItem
        let updates: AppUpdates
        let feed = FirstRunFeedTests.Stage()
        private(set) var did: [Did] = []
        private var time = ContinuousClock.now
        private(set) var model: FirstRunModel?

        init(
            _ mode: FirstRunStart.Mode = .live, isTrue: Bool = true, kept: SettingValue? = nil,
            login status: LoginItemStatus = .off, lasts: Bool = true, setup: UpdateSetup? = nil,
            isAutomatic: Bool = true
        ) {
            storage = ScriptedStorage(kept.map { [FirstRunFlow.key: $0] } ?? [:])
            login = ScriptedLoginItem(status, isInPlaceThatLasts: lasts)
            updates = AppUpdates(
                setup: setup ?? UpdateFixtures.setup(), isTold: false,
                answers: UpdateAnswerStore(storage: ScriptedStorage()),
                acts: .init(showWindow: {}, closeWindow: {}, openDownloadPage: {}, sayAnswer: {}),
                now: { UpdateFixtures.now }, makeService: { ScriptedUpdater(isAutomatic: isAutomatic) }
            )
            let isLive = mode == .live
            model = FirstRunModel(
                mode: mode, isTrueOfLiveMode: isTrue, isInPlaceThatLasts: lasts, storage: isLive ? storage : nil,
                loginItem: LoginItemModel(service: isLive ? login : nil), updates: updates, feed: feed.feed,
                acts: FirstRunModel.Acts(
                    showWindow: { [unowned self] in did.append(.showWindow) },
                    closeWindow: { [unowned self] in
                        did.append(.closeWindow)
                        model?.windowClosed()
                    },
                    tellUpdates: { [unowned self] in
                        // What was kept comes before what is told, so a quit in between asks nothing twice.
                        did += storage.changes.compactMap { change in
                            guard case let .number(number) = change.value else { return nil }
                            return .keep(number)
                        }
                        did.append(.tellUpdates($0))
                        updates.handle(.told(isAutomatic: $0))
                    }
                ),
                time: { [unowned self] in time }
            )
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
    }

    /// A first run that has begun.
    private static func begun(_ stage: Stage) async throws -> (Stage, FirstRunModel) {
        let model = try #require(stage.model)
        await model.begin()
        return (stage, model)
    }

    // MARK: The start

    @Test func `the first start opens the window on the first screen`() async throws {
        let (stage, model) = try await Self.begun(Stage())
        #expect(stage.did == [.showWindow])
        #expect(model.page == FirstRunFlow(FirstRunFlowTests.start()).page)
        #expect(!stage.updates.model.isTold && stage.storage.changes.isEmpty)
    }

    /// The updates hear of it at every later start, with the switch as it stands, and macOS is not asked.
    @Test(arguments: [true, false])
    func `once it was kept a start opens nothing and tells the updates`(isAutomatic: Bool) async throws {
        let (stage, model) = try await Self.begun(Stage(kept: .number(1), isAutomatic: isAutomatic))
        #expect(model.page == nil)
        #expect(stage.did == [.tellUpdates(isAutomatic)])
        #expect(stage.updates.model.isTold && stage.updates.model.isStarted == isAutomatic)
        #expect(stage.login.calls.isEmpty && stage.storage.changes.isEmpty)
    }

    /// Anybody can edit the file.
    @Test(arguments: [SettingValue.text("1"), .texts(["1"]), .number(0)])
    func `what is no number of a first run counts as nothing`(kept: SettingValue) async throws {
        #expect(try await Self.begun(Stage(kept: kept)).0.did == [.showWindow])
    }

    @Test(arguments: [
        (.opensAtLogin, [.keep(1), .tellUpdates(true)]), (.off, [.showWindow]), (.offInSystemSettings, [.showWindow]),
    ] as [(LoginItemStatus, [Did])])
    func `with opening at login on it is done, by what macOS says`(status: LoginItemStatus, did: [Did]) async throws {
        #expect(try await Self.begun(Stage(login: status)).0.did == did)
    }

    /// The gate on live mode: neither the settings nor macOS is asked, and the updates stay with nobody told.
    @Test func `where it is not true of live mode yet nothing is read, shown, kept or told`() async throws {
        let (stage, model) = try await Self.begun(Stage(isTrue: false, kept: .number(1), login: .opensAtLogin))
        #expect(model.page == nil && stage.did.isEmpty)
        #expect(stage.storage.reads.isEmpty && stage.storage.changes.isEmpty && stage.login.calls.isEmpty)
        #expect(!stage.updates.model.isTold)
    }

    /// Whoever adds the tab to live mode opens the first run there. `FirstRunKeySourceTests` fails on that day.
    @Test func `the app's own answer is whether live mode has the tab that the first screen names`() {
        #expect(FirstRunModel.isTrueOfLiveMode == SettingsTab.shown(isDemo: false).contains(.privacyAndData))
    }

    @Test(arguments: [true, false])
    func `demo mode opens it when asked, and keeps and tells nothing`(isAskedFor: Bool) async throws {
        let demo = Stage(.demo(isAskedFor: isAskedFor), isTrue: false, setup: UpdateFixtures.setup(.demo))
        let (stage, model) = try await Self.begun(demo)
        #expect(stage.did == (isAskedFor ? [.showWindow] : []))
        guard isAskedFor else { return }
        // Its switch shows how a new copy has it, and can't be turned.
        model.setAutomaticUpdates(false)
        #expect(model.updateSwitch == UpdateModel(
            setup: UpdateFixtures.setup(.demo), isTold: false, isAutomatic: true, answer: nil
        ).automaticSwitch())
        #expect(model.updateSwitch?.canChange == false && model.updateSwitch?.isOn == true)
        stage.goOn(4)
        #expect(stage.did == [.showWindow, .closeWindow])
        #expect(stage.storage.reads.isEmpty && stage.storage.changes.isEmpty && stage.login.calls.isEmpty)
    }

    // MARK: Through the screens

    @Test func `the last button closes the window, keeps that it is done and tells the updates`() async throws {
        let (stage, model) = try await Self.begun(Stage())
        stage.goOn(3)
        #expect(model.page?.kind == .menuBar && stage.did == [.showWindow])
        stage.goOn()
        #expect(stage.did == [.showWindow, .closeWindow, .keep(1), .tellUpdates(true)])
        #expect(stage.updates.model.isStarted)
        // The window draws its last screen until it has gone.
        #expect(model.page?.kind == .menuBar)
    }

    @Test func `closed early it keeps and tells nothing, and Back leads back`() async throws {
        let (stage, model) = try await Self.begun(Stage())
        stage.goOn(3)
        model.goBack()
        #expect(model.page?.kind == .connections)
        model.windowClosed()
        #expect(stage.did == [.showWindow] && stage.storage.changes.isEmpty && !stage.updates.model.isTold)
    }

    @Test func `from a disk image nothing is kept or told, and a line stands for the switches`() async throws {
        let onImage = Stage(lasts: false, setup: UpdateFixtures.setup(isInApplications: false))
        let (stage, model) = try await Self.begun(onImage)
        stage.goOn(3)
        #expect(model.page?.insteadOfChoices == FirstRunWords.moveToApplications(getsUpdates: true))
        stage.goOn()
        #expect(stage.did == [.showWindow, .closeWindow] && stage.storage.changes.isEmpty)
    }

    /// The button stands where the one of the screen before stood. A double-click there would leave the last screen
    /// unread, and have Sight ask for updates.
    @Test func `the last button is taken once its screen was there for half a second`() async throws {
        let (stage, model) = try await Self.begun(Stage())
        stage.goOn(3)
        model.goOn()
        stage.wait(.milliseconds(499))
        model.goOn()
        #expect(stage.did == [.showWindow] && model.page?.kind == .menuBar)
        // Back is always taken, and the screen that comes again counts from then on.
        model.goBack()
        #expect(model.page?.kind == .connections)
        model.goOn()
        model.goOn()
        #expect(stage.did == [.showWindow] && model.page?.kind == .menuBar)
        stage.wait(.milliseconds(500))
        model.goOn()
        #expect(stage.did.last == .tellUpdates(true))
    }

    // MARK: The switch for updates

    /// A person can have turned it off in Settings, before the first run or while its window is open.
    @Test func `it stands where Settings has it until it is turned here`() async throws {
        let (stage, model) = try await Self.begun(Stage(isAutomatic: false))
        #expect(model.updateSwitch?.isOn == false)
        stage.updates.handle(.turned(isAutomatic: true))
        #expect(model.updateSwitch?.isOn == true)
        model.setAutomaticUpdates(false)
        #expect(model.updateSwitch?.isOn == false)
        #expect(stage.updates.model.isAutomatic, "the updates hear of it as the person leaves the last screen")
        stage.goOn(4)
        #expect(stage.did.last == .tellUpdates(false))
        #expect(!stage.updates.model.isAutomatic)
    }

    @Test func `left with the switch off the updater does not start`() async throws {
        let (stage, model) = try await Self.begun(Stage())
        stage.goOn(3)
        model.setAutomaticUpdates(false)
        stage.goOn()
        #expect(stage.did.last == .tellUpdates(false))
        #expect(stage.updates.model.isTold && !stage.updates.model.isStarted)
    }

    @Test func `a copy built from source has no switch, and tells the updates nothing`() async throws {
        let (stage, model) = try await Self.begun(Stage(setup: UpdateFixtures.setup(hasAddress: false)))
        #expect(model.updateSwitch == nil)
        stage.goOn(4)
        #expect(stage.did == [.showWindow, .closeWindow])
        #expect(stage.storage.changes.map(\.value) == [.number(1)])
    }

    // MARK: What it reads

    /// Only a screen that can be seen reads, and none does once the window has closed.
    @Test func `the vitals follow the screen while it can be seen`() async throws {
        let (stage, model) = try await Self.begun(Stage())
        model.setSeen(true)
        #expect(stage.feed.claims.isEmpty)
        stage.goOn()
        #expect(stage.feed.claims.last?.sources == MeterSources.all)
        model.setSeen(false)
        #expect(stage.feed.claims.last == AttentionBoard.Claim.none)
        model.setSeen(true)
        #expect(stage.feed.claims.last?.sources == MeterSources.all)
        model.windowClosed()
        #expect(stage.feed.claims.last == AttentionBoard.Claim.none)
        // The window's last word, that it went out of sight, comes after.
        let claims = stage.feed.claims.count
        model.setSeen(true)
        #expect(stage.feed.claims.count == claims)
    }
}
