// SPDX-License-Identifier: Apache-2.0

import SightExplain
@testable import SightPresentation
@testable import SightUI
import Testing

/// What joins the first run's rules with its window, the settings and the updates (docs/engineering/views.md §18.5),
/// over one start of Sight and over several. When the window opens and when the updater may start is
/// `FirstRunFlowTests`'.
@Suite(.hangCeiling)
@MainActor
struct FirstRunModelTests {
    typealias Mac = FirstRunMac
    typealias Stage = FirstRunStage
    typealias Did = FirstRunStage.Did

    /// A first run that has begun.
    private static func begun(_ stage: Stage) async throws -> (Stage, FirstRunModel) {
        let model = try #require(stage.model)
        await model.begin()
        return (stage, model)
    }

    // MARK: The start

    @Test(arguments: [true, false], [true, false])
    func `a late live start acts only once and only if the window has not closed`(
        ready: Bool, closed: Bool
    ) async throws {
        let (asked, asking) = AsyncStream<Void>.makeStream()
        let (answers, answer) = AsyncStream<Bool>.makeStream()
        let stage = Stage {
            asking.finish()
            for await value in answers {
                return value
            }
            return false
        }
        let model = try #require(stage.model)
        let start = Task { await model.begin() }
        for await _ in asked {}
        #expect(stage.did.isEmpty && stage.mac.reads == 0)
        if closed {
            model.windowClosed()
        }
        if ready {
            answer.yield(true)
        }
        answer.finish()
        await start.value
        await model.begin()
        #expect(stage.did == (ready && !closed ? [.keep(0), .showWindow] : []))
        #expect(stage.mac.reads == (ready && !closed ? 1 : 0))
        #expect(stage.updater.calls.isEmpty)
    }

    @Test func `the first start opens the window on the first screen`() async throws {
        let (stage, model) = try await Self.begun(Stage())
        #expect(stage.did == [.keep(0), .showWindow])
        #expect(model.page == FirstRunFlow(FirstRunFlowTests.start()).page)
        #expect(!stage.updates.model.isTold)
    }

    /// The updates hear of it at every later start, and macOS is not asked. The switch says whether anything starts.
    @Test(arguments: [true, false])
    func `once it was done a start opens nothing and tells the updates`(isAutomatic: Bool) async throws {
        let (stage, model) = try await Self.begun(Stage(on: Mac(kept: .number(1), isAutomatic: isAutomatic)))
        #expect(model.page == nil)
        #expect(stage.did == [.sayTold])
        #expect(stage.updates.model.isTold && stage.updater.calls == (isAutomatic ? [.start] : []))
        #expect(stage.mac.login.calls.isEmpty)
    }

    /// Anybody can edit the file.
    @Test(arguments: [SettingValue.text("1"), .texts(["1"])])
    func `what is no number counts as nothing`(kept: SettingValue) async throws {
        #expect(try await Self.begun(Stage(on: Mac(kept: kept))).0.did == [.keep(0), .showWindow])
    }

    @Test(arguments: [
        (.opensAtLogin, [.keep(1), .sayTold]), (.off, [.keep(0), .showWindow]),
        (.offInSystemSettings, [.keep(0), .showWindow]),
    ] as [(LoginItemStatus, [Did])])
    func `with opening at login on it is done, by what macOS says`(status: LoginItemStatus, did: [Did]) async throws {
        #expect(try await Self.begun(Stage(on: Mac(login: status))).0.did == did)
    }

    /// The gate on live mode: neither the settings nor macOS is asked, and the updates stay with nobody told.
    @Test func `where it is not true of live mode yet nothing is read, shown, kept or told`() async throws {
        let mac = Mac(kept: .number(1), login: .opensAtLogin)
        let (stage, model) = try await Self.begun(Stage(on: mac, isTrue: false))
        #expect(model.page == nil && stage.did.isEmpty)
        #expect(mac.reads == 0 && mac.login.calls.isEmpty && !stage.updates.model.isTold)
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
        #expect(model.updateSwitch?.canChange == false && model.updateSwitch?.isOn == true)
        stage.goOn(4)
        #expect(stage.did == [.showWindow, .closeWindow])
        #expect(stage.mac.reads == 0 && stage.mac.login.calls.isEmpty && stage.updater.calls.isEmpty)
    }

    // MARK: Through the screens

    @Test func `the last button keeps that it is done, tells the updates and closes the window`() async throws {
        let (stage, model) = try await Self.begun(Stage())
        stage.goOn(3)
        #expect(model.page?.kind == .menuBar && stage.did == [.keep(0), .showWindow])
        stage.goOn()
        #expect(stage.did == [.keep(0), .showWindow, .keep(1), .sayTold, .closeWindow])
        #expect(stage.updater.calls == [.start])
        // The window draws its last screen until it has gone.
        #expect(model.page?.kind == .menuBar)
    }

    @Test func `the button that goes back leads back`() async throws {
        let (stage, model) = try await Self.begun(Stage())
        stage.goOn(3)
        model.goBack()
        #expect(model.page?.kind == .connections)
    }

    @Test func `from a disk image nothing is kept or told, and a line stands for the switches`() async throws {
        let onImage = Stage(lasts: false, setup: UpdateFixtures.setup(isInApplications: false))
        let (stage, model) = try await Self.begun(onImage)
        stage.goOn(3)
        #expect(model.page?.insteadOfChoices == FirstRunWords.moveToApplications(getsUpdates: true))
        stage.goOn()
        #expect(stage.did == [.showWindow, .closeWindow])
    }

    /// The button stands where the one of the screen before stood. A double-click there would leave the last screen
    /// unread, and have Sight ask for updates.
    @Test func `the last button is taken once its screen was there for half a second`() async throws {
        let (stage, model) = try await Self.begun(Stage())
        stage.goOn(3)
        model.goOn()
        stage.wait(.milliseconds(499))
        model.goOn()
        #expect(stage.updater.calls.isEmpty && model.page?.kind == .menuBar)
        // Back is always taken, and the screen that comes again counts from then on.
        model.goBack()
        #expect(model.page?.kind == .connections)
        model.goOn()
        model.goOn()
        #expect(stage.updater.calls.isEmpty && model.page?.kind == .menuBar)
        stage.wait(.milliseconds(500))
        model.goOn()
        #expect(stage.updater.calls == [.start])
    }

    // MARK: What is no "Done"

    /// The red button and Command-W, as soon as the screen came or long after, and a quit, which closes the window too.
    /// None of them counts a person as told, on the last screen as little as on the first.
    @Test(arguments: [0, 1, 2, 3], [(false, .zero), (false, .seconds(60)), (true, .seconds(60))] as [(Bool, Duration)])
    func `however the window goes but by the last button, the first run comes back`(
        screens: Int, end: (byQuit: Bool, after: Duration)
    ) async throws {
        let (first, model) = try await Self.begun(Stage())
        first.goOn(screens)
        first.wait(end.after)
        if end.byQuit {
            first.quit()
        } else {
            model.windowClosed()
            first.end()
        }
        #expect(first.did == [.keep(0), .showWindow])
        #expect(first.updater.calls.isEmpty)

        let (second, _) = try await Self.begun(Stage(on: first.mac))
        #expect(second.did == [.showWindow])
        #expect(second.updater.calls.isEmpty)
    }

    // MARK: The one value for updates

    /// The switch for opening at login is stored as it is turned, and so is this one. With login on and checks off, a
    /// first run that is left without "Done" comes back, and nothing is asked for against the person's word.
    @Test(arguments: [true, false])
    func `a person who turned checks off is never asked for`(byQuit: Bool) async throws {
        let (first, model) = try await Self.begun(Stage())
        first.goOn(3)
        await first.loginItem.refresh()
        await first.loginItem.set(true)
        model.setAutomaticUpdates(false)
        if byQuit {
            first.quit()
        } else {
            model.goBack()
            model.windowClosed()
            first.end()
        }
        #expect(first.mac.login.reading.status == .opensAtLogin)

        let (second, again) = try await Self.begun(Stage(on: first.mac))
        #expect(second.did == [.showWindow])
        #expect(again.updateSwitch?.isOn == false)
        second.goOn(4)
        #expect(second.did.suffix(2) == [.sayTold, .closeWindow])
        second.end()

        let (third, _) = try await Self.begun(Stage(on: first.mac))
        #expect(third.did == [.sayTold])
        #expect([first, second, third].allSatisfy { !$0.updater.calls.contains(.start) })
    }

    /// Settings can be open beside it. There is one value: each shows what was said last, wherever it was said.
    @Test func `the last word is the person's, in this window or in Settings`() async throws {
        let (stage, model) = try await Self.begun(Stage())
        stage.goOn(3)
        for isOn in [false, true] {
            model.setAutomaticUpdates(isOn)
            #expect(Self.isOnInSettings(stage) == isOn && model.updateSwitch?.isOn == isOn)
        }
        stage.updates.handle(.turned(isAutomatic: false))
        #expect(Self.isOnInSettings(stage) == false && model.updateSwitch?.isOn == false)
        stage.goOn()
        #expect(stage.did.last == .closeWindow)
        #expect(stage.updater.calls == [.setAutomatic(false), .setAutomatic(true), .setAutomatic(false)])
        #expect(!stage.updater.isAutomatic)
    }

    private static func isOnInSettings(_ stage: Stage) -> Bool? {
        stage.updates.model.updateSettings(now: UpdateFixtures.now, formatter: UpdateFixtures.formatter).automatic?.isOn
    }

    /// In Settings the switch starts the updater as it is turned on, which is the person's own act. Here "Done" does.
    @Test func `turned on here it is stored, and starts nothing before the last button`() async throws {
        let (stage, model) = try await Self.begun(Stage(on: Mac(isAutomatic: false)))
        stage.goOn(3)
        #expect(model.updateSwitch?.isOn == false)
        model.setAutomaticUpdates(true)
        #expect(stage.updater.calls == [.setAutomatic(true)])
        stage.goOn()
        #expect(stage.updater.calls == [.setAutomatic(true), .start])
    }

    @Test func `a copy built from source has no switch, and tells the updates nothing`() async throws {
        let (stage, model) = try await Self.begun(Stage(setup: UpdateFixtures.setup(hasAddress: false)))
        #expect(model.updateSwitch == nil)
        stage.goOn(4)
        #expect(stage.did == [.keep(0), .showWindow, .keep(1), .closeWindow])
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
