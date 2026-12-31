// SPDX-License-Identifier: Apache-2.0

import Foundation
import Observation
import SightCore
import SightExplain
@testable import SightPresentation
import Testing

/// The row "Delete everything" (M6-16; docs/engineering/views.md §20.3): it asks first, deletes once, and never says
/// "deleted" of a try that failed.
@Suite(.hangCeiling)
@MainActor
struct DeleteEverythingModelTests {
    static let now = Date(timeIntervalSince1970: 1_796_810_520)
    static let formatter = SightFormatter(
        locale: Locale(identifier: "en_US"), calendar: Calendar(identifier: .gregorian), timeZone: .gmt
    )
    static let never = RecordStanding.open(deleted: nil, leftovers: nil)
    static let clearing = RecordStanding.open(deleted: now, leftovers: .clearing)

    static func line(_ model: DeleteEverythingModel) -> String? {
        model.line(now: now, formatter: formatter)
    }

    static func words(_ standing: RecordStanding) -> String? {
        DeleteEverythingText.line(standing, now: now, formatter: formatter)
    }

    @Test func `nothing is deleted before the question is answered with yes`() async {
        let eraser = ScriptedEraser(Self.never, afterErasing: Self.clearing)
        let model = DeleteEverythingModel(eraser: eraser)
        #expect(Self.line(model) == nil)
        model.confirm()
        model.ask()
        #expect(model.stage == .asking)
        #expect(!model.canAsk)
        model.cancel()
        #expect(model.stage == .idle)
        model.confirm()
        await model.task?.value
        #expect(eraser.erasures == 0)
        #expect(model.canAsk)
    }

    @Test func `two presses of the button delete once, and the line follows the act`() async {
        let eraser = ScriptedEraser(Self.never, afterErasing: Self.clearing)
        let model = DeleteEverythingModel(eraser: eraser)
        eraser.gate.hold()
        model.ask()
        #expect(model.pendingChange == nil)
        model.confirm()
        #expect(model.pendingChange == model.task)
        model.confirm()
        await eraser.gate.began()
        #expect(model.stage == .deleting)
        #expect(Self.line(model) == DeleteEverythingText.deleting)
        model.ask()
        model.confirm()
        #expect(model.stage == .deleting)
        eraser.gate.letGo()
        await model.task?.value
        #expect(eraser.erasures == 1)
        #expect(model.pendingChange == nil)
        #expect(model.stage == .idle)
        #expect(Self.line(model) == Self.words(Self.clearing))
    }

    @Test(arguments: EraseFailure.allCases)
    func `a try that failed says why until the window closes, and the next try can work`(why: EraseFailure) async {
        let eraser = ScriptedEraser(Self.never)
        eraser.failure = why
        let model = DeleteEverythingModel(eraser: eraser)
        model.ask()
        model.confirm()
        await model.task?.value
        #expect(model.failure == why)
        #expect(Self.line(model) == why.text)
        #expect(model.canAsk)

        eraser.afterErasing = Self.clearing
        model.ask()
        model.confirm()
        await model.task?.value
        #expect(model.failure == nil)
        #expect(Self.line(model) == Self.words(Self.clearing))
    }

    @Test func `a failure that was shown is forgotten when the window closes`() async {
        let model = DeleteEverythingModel(eraser: ScriptedEraser(Self.never))
        model.ask()
        model.confirm()
        await model.task?.value
        model.closed()
        #expect(Self.line(model) == nil)
    }

    /// The person did not see it fail, so it is said when the window opens again.
    @Test func `the window closes while it deletes: it goes on, and a failure is told later`() async {
        let eraser = ScriptedEraser(Self.never)
        let model = DeleteEverythingModel(eraser: eraser)
        eraser.gate.hold()
        model.ask()
        model.confirm()
        await eraser.gate.began()
        model.closed()
        #expect(model.stage == .deleting)
        eraser.gate.letGo()
        await model.task?.value
        #expect(eraser.erasures == 1)
        #expect(Self.line(model) == EraseFailure.other.text)
    }

    /// The record is asked nothing in the middle of being deleted, whoever opens the page then. Its answer stands once
    /// the act is over, so nothing has to be asked for the line to be right.
    @Test(arguments: [true, false])
    func `the window closes and opens again in the middle: nothing is asked until it is over`(works: Bool) async {
        let eraser = ScriptedEraser(Self.never, afterErasing: works ? Self.clearing : nil)
        let model = DeleteEverythingModel(eraser: eraser)
        await model.refresh()
        #expect(eraser.looks == 1)
        eraser.gate.hold()
        model.ask()
        model.confirm()
        // Before the act has had its first turn, and once it is under way.
        await model.refresh()
        await eraser.gate.began()
        model.closed()
        await model.refresh()
        #expect(eraser.looks == 1)
        #expect(Self.line(model) == DeleteEverythingText.deleting)
        #expect(!model.canAsk)

        eraser.gate.letGo()
        await model.task?.value
        #expect(eraser.looks == 1 && eraser.erasures == 1)
        #expect(Self.line(model) == (works ? Self.words(Self.clearing) : EraseFailure.other.text))
        await model.refresh()
        #expect(eraser.looks == 2)
    }

    @Test func `the window closes at the question: nothing is deleted`() async {
        let eraser = ScriptedEraser(Self.never, afterErasing: Self.clearing)
        let model = DeleteEverythingModel(eraser: eraser)
        model.ask()
        model.closed()
        #expect(model.stage == .idle)
        model.confirm()
        await model.task?.value
        #expect(eraser.erasures == 0)
    }

    /// A quit while the question stands leaves everything as it was (§17.4), and what an answer began needs neither the
    /// sheet, nor the page, nor whoever made the model to come to its end.
    @Test(arguments: [false, true])
    func `what goes with the question has begun nothing, and what was begun does not go with it`(yes: Bool) async {
        let eraser = ScriptedEraser(Self.never, afterErasing: Self.clearing)
        var model: DeleteEverythingModel? = DeleteEverythingModel(eraser: eraser)
        eraser.gate.hold()
        model?.ask()
        #expect(eraser.erasures == 0)
        if yes {
            model?.confirm()
            await eraser.gate.began()
        }
        let act = model?.task
        model = nil
        #expect(eraser.standing == Self.never)
        eraser.gate.letGo()
        await act?.value
        #expect(eraser.erasures == (yes ? 1 : 0))
        #expect(eraser.standing == (yes ? Self.clearing : Self.never))
    }

    /// Where the disk has no room to clear one app's past, deleting everything is a way out.
    @Test(arguments: RecordStanding.Leftovers.allCases)
    func `everything can be deleted while something is still to be cleared`(leftovers: RecordStanding.Leftovers) async {
        let eraser = ScriptedEraser(.open(deleted: nil, leftovers: leftovers), afterErasing: Self.clearing)
        let model = DeleteEverythingModel(eraser: eraser)
        #expect(model.canAsk)
        model.ask()
        model.confirm()
        await model.task?.value
        #expect(eraser.erasures == 1)
    }

    @Test(arguments: [RecordStanding.opening, .notOpen])
    func `a record that is not open can't be deleted, and the row says why`(standing: RecordStanding) {
        let model = DeleteEverythingModel(eraser: ScriptedEraser(standing))
        #expect(!model.canAsk)
        model.ask()
        #expect(model.stage == .idle)
        #expect(Self.line(model) == Self.words(standing))
    }

    @Test func `a record that closes at the question is not touched, and a failure gives way to it`() async {
        let eraser = ScriptedEraser(Self.never)
        let model = DeleteEverythingModel(eraser: eraser)
        model.ask()
        model.confirm()
        await model.task?.value
        model.ask()
        eraser.standing = .notOpen
        model.confirm()
        await model.task?.value
        #expect(eraser.erasures == 1)
        #expect(model.stage == .idle)
        #expect(Self.line(model) == Self.words(.notOpen))
    }

    @Test func `demo mode deletes nothing and says so`() async {
        let model = DeleteEverythingModel(eraser: nil)
        #expect(!model.canAsk)
        model.ask()
        model.confirm()
        await model.refresh()
        #expect(model.stage == .idle)
        #expect(Self.line(model) == DeleteEverythingText.demoMode)
    }

    /// The page keeps no copy of how the record stands, so the line goes when the files are clear.
    @Test func `the line follows the record as it stands`() async {
        let eraser = ScriptedEraser(Self.clearing)
        let model = DeleteEverythingModel(eraser: eraser)
        await model.refresh()
        #expect(eraser.looks == 1)
        await confirmation { changed in
            withObservationTracking {
                _ = Self.line(model)
            } onChange: {
                changed()
            }
            eraser.standing = .open(deleted: Self.now, leftovers: nil)
        }
        #expect(Self.line(model) == Self.words(.open(deleted: Self.now, leftovers: nil)))
    }
}
