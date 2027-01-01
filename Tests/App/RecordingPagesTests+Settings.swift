// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightActorsSessions
import SightCore
import SightExplain
@testable import SightPresentation
import SightStore
@testable import SightUI
import Synchronization
import Testing

extension RecordingPagesTests {
    private static var formatter: SightFormatter {
        SightFormatter(
            locale: Locale(identifier: "en_US"), calendar: Calendar(identifier: .gregorian), timeZone: .gmt
        )
    }

    /// The window (or the tab) goes and comes back while everything is being deleted.
    @Test(arguments: [false, true])
    func `the row hears that the copies are gone`(reopened: Bool) async throws {
        let rig = try RecordingRig()
        let run = Run(rig)
        try await run.start()
        let models = run.pages.privacy
        await models.refresh()
        let answers = try #require(await run.owner.started.store?.answers)
        let program = try #require(ProgramSignature(storedTeam: "EXAMPLETM1", storedIdentifier: "com.example.reader"))
        try await answers.keep(.agent, for: program)
        func line() -> String {
            models.deleting.line(now: run.wiring.now(), formatter: Self.formatter) ?? "none"
        }
        try await rig.alongside("BEGIN; SELECT * FROM program_answer") {
            try await rig.whileWriterIsBusy {
                models.deleting.ask()
                models.deleting.confirm()
                try await rig.wait { await run.owner.deletion != nil }
                if reopened {
                    await reopen(models)
                }
            }
            await models.deleting.task?.value
            #expect(line().contains("may still be in its files"))
        }
        await run.owner.pullEnded()
        #expect(try rig.count("SELECT count(*) FROM program_answer_debt") == 0)
        let store = try #require(await run.owner.started.store)
        // What the store's own timer does ten minutes later.
        await store.flows.compactIfOwed()
        let time = try #require(try await store.flows.lastErased())
        #expect(await run.owner.record() == .open(deleted: time, leftovers: nil))

        try await rig.wait { !line().contains("may still be in its files") }
        #expect(!line().contains("may still be in its files"))
        await run.stop()
    }

    private func reopen(_ models: PrivacyModels) async {
        models.hide?()
        models.deleting.closed()
        models.browsers.closed()
        await models.refresh()
    }

    @Test func `a list reopened during clearing hears when the browser's places are gone`() async throws {
        let rig = try RecordingRig()
        let run = Run(rig)
        try await run.start()
        try await rig.record(1, by: run.owner, count: 1)
        let models = run.pages.privacy
        await models.refresh()
        let list = models.browsers
        let before = try #require(list.browsers?.count)
        list.add()
        await list.task?.value
        guard case .adding = list.stage else { throw Missing.page }
        let blocked = RecordingWait()
        defer { blocked.release() }
        rig.apps.answers.withLock { $0.wait = blocked }
        list.confirm()
        try await blocked.reached()
        await reopen(models)
        try await rig.whileWriterIsBusy {
            blocked.release()
            try await rig.wait { list.browsers?.last?.clearing == .underWay }
            await reopen(models)
            #expect(list.browsers?.count == before + 1)
            #expect(list.browsers?.last?.clearing == .underWay)
            try await rig.wait { run.pages.report.notice == .clearing }
        }
        await list.task?.value
        try await rig.wait { list.browsers?.last?.clearing == nil && run.pages.report.days != nil }
        #expect(list.browsers?.count == before + 1)
        #expect(list.canChange && models.deleting.canAsk)
        #expect(try rig.places() == .none)
        await run.stop()
    }

    @Test func `a second copy explains both disabled rows and the list`() async throws {
        let rig = try RecordingRig()
        let first = try await rig.running()
        let run = Run(rig)
        await run.owner.start()
        let models = run.pages.privacy
        await models.refresh()
        let words = RecordingNotice.anotherCopy.line
        let page = PrivacyAndDataPage(
            deleting: models.deleting, browsers: models.browsers, checks: .builtFromSource,
            now: run.wiring.now(), formatter: Self.formatter
        )
        #expect(!page.yourData.isEnabled && !page.browsers.isEnabled)
        #expect(page.yourData.status == words && page.browsers.status == words)
        #expect(models.browsers.page(models.sentences).line == .always(words))
        await run.stop()
        _ = await first.stop(.quit)
    }
}
