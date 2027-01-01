// SPDX-License-Identifier: Apache-2.0

import AppKit
import SightActorsCore
import SightActorsSessions
import SightCore
import SightExplain
@testable import SightPresentation
import SightSampling
import SightStore
@testable import SightUI
import SightVitals
import Synchronization
import Testing

extension RecordingPagesTests {
    enum Failure: CaseIterable, Sendable {
        case second, link, damaged, newer, locked, lists, unknown, clock, refused

        var notice: RecordingNotice {
            switch self {
            case .second: .anotherCopy
            case .link, .locked: .notOpened
            case .clock, .refused: .paused
            case .damaged: .damage
            case .newer: .newer
            case .lists: .lists
            case .unknown: .writeFailed
            }
        }
    }

    private func failing(_ rig: RecordingRig, with failure: Failure, question: RecordingWait) throws -> Run {
        switch failure {
        case .link:
            try FileManager.default.createSymbolicLink(
                at: rig.file, withDestinationURL: rig.folder.appending(path: "missing")
            )
        case .lists: rig.apps.answers.withLock { $0.registry = false }
        case .unknown: rig.apps.answers.withLock { $0.question = question }
        default: break
        }
        return Run(rig) { parts in
            let open = parts.open
            parts.open = { url in
                switch failure {
                case .damaged: throw StoreError.failedIntegrityCheck
                case .newer: throw StoreError.newerSchema
                case .locked: throw StoreError.cannotOpen
                case .clock:
                    let database = try await open(url)
                    try rig.execute("""
                    CREATE TRIGGER refuse BEFORE INSERT ON metric_progress BEGIN SELECT RAISE(ABORT, 'no'); END
                    """)
                    return database
                case .refused:
                    let database = try await open(url)
                    try rig.execute("""
                    CREATE TRIGGER refuse BEFORE INSERT ON flow_run BEGIN SELECT RAISE(ABORT, 'no'); END
                    """)
                    return database
                default: return try await open(url)
                }
            }
        }
    }

    @MainActor private final class Finished: SettingsStorage {
        func setting(forKey _: String) -> SettingValue? {
            .number(1)
        }

        func keep(_: SettingValue?, forKey _: String) {}
    }

    private func checkUpdates(_ run: Run) async throws {
        let updater = PlayedUpdater()
        let updates = try AppUpdates.played(by: updater) {}
        let first = FirstRunModel(
            mode: .live, ready: { await run.pages.ready() }, isInPlaceThatLasts: true,
            storage: Finished(), loginItem: LoginItemModel(service: nil), updates: updates,
            feed: run.wiring.makeFirstRunFeed(board: run.board) { run.presenter.picture },
            acts: FirstRunModel.Acts(
                showWindow: { Issue.record("Already finished") }, closeWindow: {},
                chooseUpdates: { _ in }, sayTold: { updates.handle(.told) }
            )
        )
        await first.begin()
        #expect(first.page == nil && updates.model.isTold && updater.calls == ["start"])
    }

    @Test(arguments: Failure.allCases)
    func `a failed start tells all five pages and leaves vitals alone`(_ failure: Failure) async throws {
        let rig = try RecordingRig()
        let first = failure == .second ? try await rig.running() : nil
        let question = RecordingWait()
        let retry = RecordingWait()
        defer {
            question.release()
            retry.release()
        }
        let run = try failing(rig, with: failure, question: question)
        #expect(run.pages.report.notice == .opening)
        await run.show()
        #expect(run.presenter.picture != nil)
        let start = Task { await run.owner.start() }
        if failure == .unknown {
            try await question.reached()
            rig.apps.answers.withLock { $0.question = retry }
            rig.time.clock.pass(.seconds(31))
            try await retry.reached()
            try await rig.wait { run.pages.report.hold == .defaultBrowserUnknown }
        }
        if failure == .refused {
            try await rig.wait { await run.owner.started.pipeline != nil }
            try await rig.advance {
                let standing = await run.owner.standing
                return standing == .recording || standing == .pipelineNotOpen
            }
        }
        await start.value
        let standing = await run.owner.standing
        try await rig.wait { run.pages.report.standing == standing }
        try await run.settle()
        try await checkUpdates(run)
        #expect(standing != .recording)
        #expect(run.pages.report.notice == failure.notice)
        #expect(run.showing(failure.notice))
        #expect(run.presenter.picture != nil && run.now.vitalsBuilt > 0)
        #expect(run.pages.report.hasStore == [Failure.clock, .refused, .lists, .unknown].contains(failure))
        if failure == .refused {
            guard case .open = run.wiring.history.current.state else { throw Missing.page }
            await run.pages.privacy.refresh()
            #expect(run.pages.privacy.deleting.canAsk)
            #expect(failure.notice.line == "Sight isn't recording new connections.")
            #expect(try rig.count("SELECT count(*) FROM flow_run") == 0)
        }
        if failure == .unknown {
            #expect(failure.notice.title == "Sight isn't recording new connections.")
            #expect(failure.notice.detail == "Sight keeps trying, but there may be gaps in the record.")
        }
        await run.stop()
        _ = await first?.stop(.quit)
    }

    @Test(arguments: [true, false])
    func `midnight and a clock set back each begin one day including across sleep`(slept: Bool) async throws {
        let run = try Run(RecordingRig())
        try await run.start()
        try await run.rig.record(1, by: run.owner, count: 1)
        await run.show()
        try await run.settle()
        let before = run.owner.browserSessions.edition.day
        let checks = run.rig.apps.answers.withLock { $0.checked.count }
        run.pages.clockChanged(woke: false)
        run.rig.time.pageOffset.withLock { $0 = 86400 }
        run.pages.clockChanged(woke: slept)
        run.pages.clockChanged(woke: false)
        #expect(run.owner.browserSessions.edition.day == before + 1)
        #expect(run.lines.isEmpty && run.places.isEmpty)
        if slept {
            try await run.rig.wait { run.rig.apps.answers.withLock { $0.checked.count } > checks }
        }
        run.rig.time.pageOffset.withLock { $0 = 0 }
        run.pages.clockChanged(woke: false)
        #expect(run.owner.browserSessions.edition.day == before + 2)
        await run.stop()
        let stopped = run.owner.browserSessions.edition.day
        run.rig.time.pageOffset.withLock { $0 = -86400 }
        run.pages.clockChanged(woke: true)
        #expect(run.owner.browserSessions.edition.day == stopped)
        #expect(run.lines.isEmpty && run.places.isEmpty)
    }

    @Test(arguments: [false, true])
    func `a browser edit with Activity open cannot bring back its place even at quit`(quit: Bool) async throws {
        let rig = try RecordingRig()
        let run = Run(rig)
        try await run.start()
        try await rig.record(1, by: run.owner, count: 1)
        await run.show()
        try await run.settle()
        let before = run.owner.browserSessions.edition
        try #require(!run.places.isEmpty)
        let models = run.pages.privacy
        await models.refresh()
        let list = models.browsers
        list.add()
        await list.task?.value
        guard case .adding = list.stage else { throw Missing.page }
        if quit {
            let gate = RecordingWait()
            defer { gate.release() }
            rig.apps.answers.withLock { $0.question = gate }
            list.confirm()
            try await gate.reached()
            let ending = Task { await run.stop() }
            try await rig.wait { await run.owner.standing == .over }
            gate.release()
            await list.task?.value
            await ending.value
            #expect(!before.isCurrent && run.lines.isEmpty && run.places.isEmpty && run.agentCounts.isEmpty)
            return
        }
        list.confirm()
        await list.task?.value
        try #require(list.refusal == nil)
        await run.owner.tellPages()
        try await run.settle()
        #expect(!before.isCurrent)
        #expect(try rig.places() == .none)
        #expect(!run.places.contains { $0.contains("203.0.113.1") })
        #expect(!run.lines.contains { $0.contains("203.0.113.1") })
        await run.stop()
    }

    @Test(arguments: [1, 2])
    func `logout and repeated Quit wait for one stop and one reply`(requests: Int) async throws {
        let rig = try RecordingRig()
        let run = Run(rig)
        try await run.start()
        let termination = Termination()
        let gate = RecordingWait()
        var replies = 0
        for _ in 0 ..< requests {
            let reply = termination.request {
                await gate.wait()
                await run.stop()
                replies += 1
            }
            #expect(reply == .terminateLater)
            try await gate.reached()
        }
        #expect(replies == 0)
        gate.release()
        await termination.ending?.value
        #expect(await run.owner.standing == .over && replies == 1)
    }
}
