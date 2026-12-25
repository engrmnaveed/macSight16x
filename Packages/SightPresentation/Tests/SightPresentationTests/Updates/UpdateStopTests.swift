// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightExplain
@testable import SightPresentation
import Testing

/// What an uninstall asks of updates (M6-03), a stage each: end what is under way, begin nothing, and save nothing that
/// the next start reads, since an uninstall can stop halfway.
@Suite(.hangCeiling)
struct UpdateStopTests {
    private typealias Fixture = UpdateFixtures

    /// The events that bring an update to a stage, and what the uninstall finds and gets there.
    struct Stage: Sendable, CustomTestStringConvertible {
        let name: String
        let events: [UpdateModel.Event]
        let stage: UninstallUpdateStage
        let steps: [UpdateModel.Step]
        /// Whether nothing is under way right after the steps.
        let isAtRest: Bool

        var testDescription: String {
            name
        }
    }

    private static let found: [UpdateModel.Event] = [
        .launched, .pressedUpdate, .found(Fixture.offer, date: Fixture.now),
    ]
    private static let agreed = found + [.readOffer, .agreed(mayReplace: true)]

    static let stages: [Stage] = [
        Stage(name: "never started", events: [], stage: .nothing, steps: [], isAtRest: true),
        Stage(name: "at rest", events: [.launched], stage: .nothing, steps: [.stop], isAtRest: true),
        Stage(name: "checking", events: [.launched, .began], stage: .nothing, steps: [.stop], isAtRest: true),
        Stage(name: "offered", events: found, stage: .nothing, steps: [.closeWindow, .putOff], isAtRest: false),
        // It would be installed when Sight quits.
        Stage(
            name: "offered, and ready since an earlier run",
            events: [.launched, .pressedUpdate, .found(Fixture.readyOffer, date: Fixture.now)],
            stage: .canBeCancelled, steps: [.closeWindow, .abandon], isAtRest: false
        ),
        Stage(
            name: "downloading", events: agreed, stage: .canBeCancelled, steps: [.closeWindow, .cancel], isAtRest: false
        ),
        Stage(
            name: "unpacking", events: agreed + [.progressed(.unpacking)], stage: .canBeCancelled,
            steps: [.closeWindow], isAtRest: false
        ),
        Stage(name: "ending", events: agreed + [.closedWindow], stage: .nothing, steps: [], isAtRest: false),
    ]

    @Test(arguments: stages)
    func `each stage is ended in its own way`(stage: Stage) {
        let before = Fixture.run(stage.events).model
        #expect(before.uninstallStage == stage.stage)
        let stopped = Fixture.run([.stopped], in: before)
        #expect(stopped.steps == stage.steps)
        #expect(stopped.model.isStopped)
        #expect((stopped.model.session == .none) == stage.isAtRest)
        #expect(stopped.model.window == nil)
        // Nothing that the next start reads: neither the setting nor an answer that was not given.
        #expect(stopped.model.isAutomatic == before.isAutomatic)
        #expect(stopped.model.answer == before.answer)
        // Whatever was left of it ends, and then the updater is let go.
        guard !stage.isAtRest else { return }
        let ended = Fixture.run([.ended], in: stopped.model)
        #expect(ended.steps == [.stop])
        #expect(ended.model.session == .none)
    }

    /// It cannot be cancelled, so the uninstall does not start, and the update goes on.
    @Test func `an update that is being installed is left alone`() {
        let installing = Fixture.run(Self.agreed + [.progressed(.unpacking), .ready]).model
        #expect(installing.uninstallStage == .beingInstalled)
        let asked = Fixture.run([.stopped], in: installing)
        #expect(asked.steps.isEmpty)
        #expect(asked.model == installing)
    }

    @Test func `an update that gets ready meanwhile is given up`() {
        let stopped = Fixture.run(Self.agreed + [.progressed(.unpacking), .stopped]).model
        let ready = Fixture.run([.ready, .ended], in: stopped)
        #expect(ready.steps == [.abandon, .stop])
        // A cancelled download can still have come through.
        let late = Fixture.run([.stopped, .ready, .ended], in: Fixture.run(Self.agreed).model)
        #expect(late.steps == [.closeWindow, .cancel, .abandon, .stop])
    }

    /// The uninstall waits for it no longer than its limit, and then says that the update is being installed.
    @Test func `an update that is still unpacked when Sight stays goes on and is installed`() {
        let stopped = Fixture.run(Self.agreed + [.progressed(.unpacking), .stopped]).model
        let resumed = Fixture.run([.resumed, .ready], in: stopped)
        #expect(resumed.steps == [.installAndReopen])
    }

    @Test func `while it is stopped no press and no check of its own begins anything`() {
        let stopped = Fixture.run([.launched, .stopped]).model
        for event in [
            UpdateModel.Event.pressedCheckNow, .pressedUpdate, .began, .launched, .readOffer, .agreed(mayReplace: true),
        ] {
            let pressed = Fixture.run([event], in: stopped)
            #expect(pressed.steps.isEmpty, "\(event)")
            #expect(pressed.model == stopped, "\(event)")
        }
        #expect(stopped.settingsRow(now: Fixture.now, formatter: Fixture.formatter).isEnabled == false)
        #expect(stopped.menuLine?.isEnabled == false)
    }

    // MARK: - Going on

    @Test func `an updater that ran runs again when Sight stays`() {
        let stopped = Fixture.run([.launched, .stopped]).model
        #expect(Fixture.run([.resumed], in: stopped).steps == [.start])
        #expect(Fixture.run([.resumed, .resumed], in: stopped).steps == [.start])
    }

    /// The uninstall calls it whether or not updates were stopped, and before the first run was left nothing starts.
    @Test func `nothing starts that did not run before`() {
        #expect(Fixture.run([.launched, .resumed], in: Fixture.model(isAutomatic: false)).steps.isEmpty)
        let early = Fixture.run([.launched, .stopped, .resumed], in: Fixture.model(isTold: false))
        #expect(early.steps.isEmpty)
        let off = Fixture.run([.launched, .stopped, .resumed], in: Fixture.model(isAutomatic: false))
        #expect(off.steps.isEmpty)
    }

    @Test func `the switch turned on meanwhile is kept and starts the updater afterwards`() {
        let off = Fixture.run([.launched, .stopped], in: Fixture.model(isAutomatic: false)).model
        let turned = Fixture.run([.turned(isAutomatic: true)], in: off)
        #expect(turned.steps == [.setAutomatic(true)])
        #expect(Fixture.run([.resumed], in: turned.model).steps == [.start])
    }
}
