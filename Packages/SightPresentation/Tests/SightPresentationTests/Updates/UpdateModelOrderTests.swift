// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightExplain
@testable import SightPresentation
import Testing

/// Goes through every state the model can come to, by every order of events, and holds the rules in each.
@Suite(.hangCeiling)
struct UpdateModelOrderTests {
    private typealias Fixture = UpdateFixtures

    /// Every way a run of the app can begin for one copy: told or not, automatic or not, with and without an answer
    /// that was kept.
    private static func beginnings(_ setup: UpdateSetup) -> [UpdateModel] {
        let kept = [
            nil, UpdateAnswer(date: Fixture.yesterday, newest: Fixture.next),
            Fixture.outOfReach(date: Fixture.yesterday),
        ]
        return [true, false].flatMap { isTold in
            [true, false].flatMap { isAutomatic in
                kept.map { Fixture.model(setup, isTold: isTold, isAutomatic: isAutomatic, answer: $0) }
            }
        }
    }

    /// Every copy that may never ask: demo mode, a test, a copy built from source, one that was not moved.
    private static let silent = UpdateSetup.Launch.allCases.flatMap { launch in
        [true, false].flatMap { hasAddress in
            [true, false].map { Fixture.setup(launch, hasAddress: hasAddress, isInApplications: $0) }
        }
    }.filter { $0 != Fixture.setup() }

    // MARK: - With an updater that keeps its side

    @Test func `with any order of presses and answers every rule holds`() {
        var seen = Set(Self.beginnings(Fixture.setup()).map(UpdateWorld.init))
        var open = Array(seen)
        var steps: Set<UpdateModel.Step> = []
        var updaters: Set<UpdateWorld.Updater> = []
        var faults: [String] = []
        while let world = open.popLast(), faults.count < 5 {
            updaters.insert(world.updater)
            faults += world.contradictions
            for move in world.moves {
                var next = world
                let made = next.make(move)
                steps.formUnion(made.steps)
                faults += made.faults
                if seen.insert(next).inserted {
                    open.append(next)
                }
            }
        }
        #expect(faults.isEmpty, "\(faults.joined(separator: "\n"))")
        // The search went everywhere: each step there is, and each thing the updater can be at but one. A ready update
        // is answered in the same moment, so the updater is never left waiting there.
        #expect(updaters == Set(UpdateWorld.Updater.allCases).subtracting([.waitsToInstall]))
        #expect(steps == Self.everyStep)
    }

    /// Each step there is. An answer is kept with the newest release that a list has named, where one was read.
    private static let everyStep: Set<UpdateModel.Step> = {
        let answers = [nil, Fixture.running, Fixture.next].flatMap { listed in
            [Fixture.next, Fixture.running].map { UpdateAnswer(date: Fixture.now, newest: $0, listed: listed) }
        } + [Fixture.running, Fixture.next].map { Fixture.outOfReach(listed: $0) }
        return Set(answers.map { .keep($0) }).union([
            .start, .stop, .setAutomatic(true), .setAutomatic(false), .check, .putOff, .download, .cancel,
            .installAndReopen, .abandon, .showWindow, .closeWindow, .openDownloadPage, .sayAnswer,
        ])
    }()

    /// Before the first run was left, only Settings can start the updater: the menus and Glance have no line then.
    @Test func `before the person was told nothing outside Settings offers a check`() {
        for start in Self.beginnings(Fixture.setup()) where !start.isTold {
            let launched = Fixture.run([.launched], in: start)
            #expect(launched.steps.isEmpty)
            #expect(launched.model.menuLine == nil)
            #expect(launched.model.glanceLine == nil)
        }
    }

    // MARK: - With any events at all

    private static let everyEvent: [UpdateModel.Event] = [
        .launched, .told, .chosen(isAutomatic: true), .chosen(isAutomatic: false), .turned(isAutomatic: true),
        .turned(isAutomatic: false), .pressedCheckNow, .pressedUpdate, .sawOffer, .readOffer,
        .agreed(mayReplace: true), .agreed(mayReplace: false), .closedWindow, .pressedDownloadPage, .stopped, .resumed,
        .began, .read(Fixture.running), .read(Fixture.next), .nothingNewer(date: Fixture.now),
        .outOfReach(Fixture.next, Fixture.obstacle, date: Fixture.now),
        .found(Fixture.offer, date: Fixture.now), .found(Fixture.readyOffer, date: Fixture.now),
        .progressed(.downloading(received: 1, expected: 2)), .progressed(.unpacking), .progressed(.installing), .ready,
        .ended,
    ] + UpdateFault.allCases.map { .failed($0) }

    @Test func `a copy that may not ask does nothing, whatever happens`() {
        #expect(Self.silent.count == 11)
        for setup in Self.silent {
            for start in Self.beginnings(setup) {
                for event in Self.everyEvent {
                    let run = Fixture.run([event], in: start)
                    // The model did not change either, so no second event can do what the first did not.
                    #expect(run.steps.isEmpty, "\(event) in \(setup)")
                    #expect(run.model == start, "\(event) in \(setup)")
                }
            }
        }
    }

    /// A switch that is turned and jumps back is broken to the person who turned it. So it can be used exactly where
    /// turning it is taken, also while Sight is about to be removed, and it is never usable where it is not shown.
    @Test func `the switch can be turned exactly where that changes something`() {
        for start in ([Fixture.setup()] + Self.silent).flatMap(Self.beginnings) {
            for events in [[], [.launched], [.launched, .stopped]] as [[UpdateModel.Event]] {
                let model = Fixture.run(events, in: start).model
                let turned = Fixture.run([.turned(isAutomatic: !model.isAutomatic)], in: model).model
                #expect(model.isSwitchEnabled == (turned.isAutomatic != model.isAutomatic), "\(model)")
                #expect(model.hasSwitch || !model.isSwitchEnabled, "\(model)")
            }
        }
    }

    /// An updater that says things out of turn still gets nothing the person did not agree to.
    @Test func `with events in any order nothing starts, stops, downloads or installs without its reason`() {
        struct State: Hashable {
            var model: UpdateModel
            /// Whether the offer in the window was there long enough to be read.
            var isRead = false
            var hasAgreed = false

            mutating func take(_ event: UpdateModel.Event) -> [UpdateModel.Step] {
                let (before, isYes) = (model.session, isRead && event == .agreed(mayReplace: true))
                let steps = model.handle(event)
                hasAgreed = isYes || (hasAgreed && !steps.contains(.cancel) && event != .ended)
                if case .offered = model.session, before == model.session {
                    isRead = event == .readOffer || (isRead && event != .sawOffer)
                } else {
                    isRead = false
                }
                return steps
            }
        }
        var seen = Set(Self.beginnings(Fixture.setup()).map { State(model: $0) })
        var open = Array(seen)
        var faults: [String] = []
        while let state = open.popLast(), faults.count < 5 {
            for event in Self.everyEvent {
                var next = state
                let steps = next.take(event)
                let isStartWrong = steps.contains(.start) && (state.model.isStarted || !Self.mayStart(
                    state.model,
                    event
                ))
                let isEarly = !next.model.isStarted && steps.contains { !Self.comesBeforeStart($0) }
                let isTaken = steps.contains(.download) && !(state.isRead && event == .agreed(mayReplace: true))
                let isForced = steps.contains(.installAndReopen) && !next.hasAgreed
                let opensItself = steps.contains(.showWindow) && event != .pressedUpdate
                let isLate = next.model.isStopped && steps.contains(where: Self.beginsSomething)
                let mayStop = next.model.isStopped && (event == .stopped || (state.model.isStopped && event == .ended))
                let isStopWrong = steps.contains(.stop) && !mayStop
                if isStartWrong || isEarly || isTaken || isForced || opensItself || isLate || isStopWrong {
                    faults.append("\(event) in \(state) gives \(steps)")
                }
                if seen.insert(next).inserted {
                    open.append(next)
                }
            }
        }
        #expect(faults.isEmpty, "\(faults.joined(separator: "\n"))")
        #expect(seen.count > 100)
    }

    private static func mayStart(_ model: UpdateModel, _ event: UpdateModel.Event) -> Bool {
        switch event {
        case .launched: model.isTold && model.isAutomatic
        case .told: model.isAutomatic && !model.isStopped
        case .turned(isAutomatic: true), .pressedCheckNow, .pressedUpdate: !model.isStopped
        // Only where it ran before the uninstall was asked for, or where the person did one of these things meanwhile.
        case .resumed: model.isStopped && model.startsAgain
        default: false
        }
    }

    /// What needs no updater, or can be told to one that was not started. Leaving a find or a ready update alone is the
    /// answer to an updater that speaks before it was started, and `stop` is what leaves none.
    private static func comesBeforeStart(_ step: UpdateModel.Step) -> Bool {
        switch step {
        case .setAutomatic, .showWindow, .closeWindow, .openDownloadPage, .putOff, .abandon, .stop: true
        case .start, .check, .download, .cancel, .installAndReopen, .keep, .sayAnswer: false
        }
    }

    /// What may not come any more once Sight is about to be removed.
    private static func beginsSomething(_ step: UpdateModel.Step) -> Bool {
        [.start, .check, .download, .installAndReopen, .showWindow].contains(step)
    }
}
