// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightActorsSessions
import SightExplain
@testable import SightPresentation
@testable import SightUI
import Synchronization
import Testing

extension RecordingPagesTests {
    @Test func `a refused deletion restores the failed clearing at once`() async throws {
        let rig = try RecordingRig()
        let previous = try await rig.running()
        try await rig.record(1, by: previous, count: 1)
        _ = await previous.stop(.quit)
        rig.apps.answers.withLock { $0.named = .app(RecordingApps.app()) }
        // The new browser has a destination to clear. Refuse that update, then the erase of an unknown table.
        try rig.execute("""
        CREATE TRIGGER refuse BEFORE UPDATE OF destination ON flow BEGIN SELECT RAISE(ABORT, 'no'); END;
        """)
        let run = Run(rig)
        await run.show()
        let start = Task { await run.owner.start() }
        try await rig.advance {
            await run.owner.tellPages()
            return run.pages.report.notice == .clearingFailed
        }
        try rig.execute("CREATE TABLE extra (a INTEGER)")
        let deleting = run.pages.privacy.deleting
        await deleting.refresh()
        try #require(deleting.canAsk)
        try await rig.whileWriterIsBusy {
            deleting.ask()
            deleting.confirm()
            try await rig.wait { run.pages.report.deleting || deleting.stage != .deleting }
            #expect(run.showing(.deleting))
        }
        await deleting.task?.value
        #expect(deleting.failure == .other)
        rig.time.clock.pass(.milliseconds(1))
        await run.owner.tellPages()
        try await rig.wait { run.pages.report.reportedAt == rig.time.wallTime() }
        #expect(run.pages.report.clearing == .clearingFailed)
        let restored = run.showing(.clearingFailed)
        #expect(restored)
        let stopping = Task { await run.stop() }
        try await rig.advance { await run.owner.standing == .over }
        rig.time.clock.pass(.seconds(1))
        await stopping.value
        await start.value
    }

    @Test(arguments: [false, true])
    func `a deletion follows the first start but not a later retry for missing lists`(retry: Bool) async throws {
        let rig = try RecordingRig()
        let first = RecordingWait(), again = RecordingWait(), opening = RecordingWait()
        defer { [first, again, opening].forEach { $0.release() } }
        rig.apps.answers.withLock { $0.wait = first }
        let run = Run(rig) { parts in
            let open = parts.opening
            parts.opening = { pipeline, limit in
                await opening.wait()
                return await open(pipeline, limit)
            }
        }
        await run.show()
        let start = Task { await run.owner.start() }
        try await first.reached()
        if retry {
            rig.apps.answers.withLock { $0.wait = again }
            rig.time.clock.pass(.seconds(31))
            await start.value
            try await again.reached()
            try #require(await run.owner.standing == .noLists)
        }
        let deleting = run.pages.privacy.deleting
        await deleting.refresh()
        try #require(deleting.canAsk)
        deleting.ask()
        deleting.confirm()
        await deleting.task?.value
        try #require(deleting.failure == nil)
        try await rig.wait { run.pages.report.standing == (retry ? .noLists : .starting) }
        #expect(run.showing(retry ? .lists : .deleting))
        if retry {
            rig.time.clock.pass(.seconds(3600))
            again.release()
        } else {
            first.release()
        }
        try await rig.wait { run.pages.report.standing == .opening }
        let notice = run.pages.report.notice
        #expect(notice == (retry ? .opening : .deleting))
        opening.release()
        try await rig.advance { await run.owner.firstMinuteEnded }
        await start.value
        let standing = await run.owner.standing
        #expect(standing == .recording)
        if standing == .recording {
            try await rig.wait { run.pages.report.standing == .recording }
            #expect(run.pages.report.days != nil)
        }
        await run.stop()
    }

    @Test func `the first runs after the lists return do not inherit a past deletion`() async throws {
        let rig = try RecordingRig()
        rig.apps.answers.withLock { $0.registry = false }
        let run = Run(rig)
        await run.owner.start()
        try await rig.wait { await run.owner.firstMinuteEnded }
        try #require(await run.owner.standing == .noLists)
        let deleting = run.pages.privacy.deleting
        await deleting.refresh()
        try #require(deleting.canAsk)
        deleting.ask()
        deleting.confirm()
        await deleting.task?.value
        try #require(deleting.failure == nil)
        try await rig.wait { run.pages.report.standing == .noLists }

        rig.apps.answers.withLock { $0.registry = true }
        await run.owner.lookAgain()
        let standing = await run.owner.standing
        guard standing == .opening else {
            await run.stop()
            Issue.record("Expected the first opening, got \(standing)")
            return
        }
        await run.owner.tellPages()
        try await rig.wait { run.pages.report.standing == .opening }
        #expect(!run.pages.report.deleting)
        #expect(run.pages.report.notice == .opening)
        let opening = Task { await run.owner.openRuns() }
        try await rig.advance { run.pages.report.standing == .recording }
        await opening.value
        await run.stop()
    }

    @Test(arguments: [0, 30])
    func `the deletion notice lasts until the replacement runs open`(seconds: Int) async throws {
        let rig = try RecordingRig()
        let run = Run(rig)
        try await run.start()
        try await rig.record(1, by: run.owner, count: 1)
        try await rig.look(0, by: run.owner)
        await run.show()
        let system = run.pages.sections.system(.hour)
        system.setPage(.overview)
        await system.settle()
        try await run.settle()
        let deleting = run.pages.privacy.deleting
        await run.pages.privacy.refresh()
        try #require(!run.lines.isEmpty && deleting.canAsk)
        func confirm() async throws {
            deleting.ask()
            deleting.confirm()
            try await rig.wait { run.pages.report.deleting || deleting.stage != .deleting }
            checkNotice(run, system)
        }
        if seconds == 0 {
            try await confirm()
        } else {
            try await rig.whileWriterIsBusy {
                try await confirm()
                try await rig.wait { await run.owner.deletion != nil }
                rig.time.clock.pass(.seconds(seconds))
                await run.owner.tellPages()
                checkNotice(run, system)
            }
        }
        await deleting.task?.value
        try #require(deleting.failure == nil && deleting.stage == .idle)
        // Make the owner's next report distinguishable from the one set by the button.
        rig.time.clock.pass(.milliseconds(1))
        await run.owner.tellPages()
        try await rig.wait { run.pages.report.reportedAt == rig.time.wallTime() }
        #expect(run.pages.report.standing == .opening)
        await system.settle()
        checkNotice(run, system)
        try await rig.advance { run.pages.report.standing == .recording }
        let service = try #require(run.pages.report.service)
        try await rig.advance { await service.snapshot().firstPassEnded }
        try await rig.look(0, by: run.owner)
        await run.owner.glanceOpens()
        await system.settle()
        try await run.settle()
        try checkEmptyDay(run)
        #expect(system.overview?.notices.isEmpty == true)
        system.close()
        await run.stop()
    }

    private func checkNotice(_ run: Run, _ system: SystemFeed) {
        #expect(run.pages.report.deleting)
        #expect(run.showing(.deleting))
        #expect(run.now.page.status == nil)
        #expect(run.glance.status.sentence == GlanceStatusText.sentence)
        #expect(system.overview?.notices.isEmpty == true)
    }

    private func checkEmptyDay(_ run: Run) throws {
        #expect(run.pages.report.notice == nil)
        guard case let .timeline(activity) = run.activity.page,
              case let .empty(network) = run.network.page,
              case let .list(agents) = run.agents.page,
              case let .listed(now) = run.now.page.content,
              case let .listed(glance) = run.glance.actors else { throw Missing.page }
        #expect(activity.isEmpty && activity.nothing == network.title)
        #expect(activity.notes == network.notes)
        #expect(agents.status == AgentsText.emptyTitle)
        #expect(now.isEmpty && glance.isEmpty)
        #expect(run.now.page.status == run.glance.status)
        #expect(run.glance.status.sentence == GlanceStatusText.sentence)
    }
}
