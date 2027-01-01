// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightActorsSessions
import SightCore
import SightExplain
@testable import SightPresentation
import SightSampling
import SightUI
import Synchronization
import Testing

extension RecordingPagesTests {
    @Test(arguments: [true, false])
    func `an open page raises the look to a second and only while it is open`(before: Bool) async throws {
        let rig = try RecordingRig()
        let run = Run(rig)
        if before {
            run.board.claim(.init(connections: true), for: .connections)
        }
        try await run.start()
        if !before {
            run.board.claim(.init(connections: true), for: .connections)
        }
        let sampler = try #require(await run.owner.started.sampler)
        for _ in 0 ..< 200 where await sampler.status.interval != .seconds(1) {
            rig.time.clock.pass(.seconds(1))
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(await sampler.status.interval == .seconds(1))
        run.board.withdraw(.connections)
        for _ in 0 ..< 200 where await sampler.status.interval != .seconds(5) {
            rig.time.clock.pass(.seconds(1))
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(await sampler.status.interval == .seconds(5))
        await run.stop()
    }

    @Test func `writes that fail stand over the day and go with the recovery`() async throws {
        let rig = try RecordingRig()
        let run = Run(rig)
        try await run.start()
        try await rig.record(1, by: run.owner, count: 1)
        await run.show()
        try await run.settle()
        try rig.execute("CREATE TRIGGER hold_batch BEFORE INSERT ON flow BEGIN SELECT * FROM missing_table; END")
        try await rig.look(2, by: run.owner)
        try await rig.advance {
            await run.owner.glanceOpens()
            return run.pages.report.consecutiveFailures > 0
        }
        try await run.settle()
        #expect(run.pages.report.notice == .writeFailed)
        #expect(!run.places.isEmpty)
        try rig.execute("DROP TRIGGER hold_batch")
        try await rig.advance {
            await run.owner.glanceOpens()
            return run.pages.report.notice == nil
        }
        try await run.settle()
        #expect(run.places.contains { $0.contains("203.0.113.2") })
        await run.stop()
    }

    @Test func `one signature still waiting withholds the count even after processes were seen`() async throws {
        let rig = try RecordingRig()
        rig.reads.waitingForSignatures.withLock { $0 = true }
        rig.reads.others.withLock {
            $0 = [RecordingReads.Extra(
                key: ProcessKey(pid: 101, startMicroseconds: 10),
                path: ObservedString("/Applications/Extra.app/Contents/MacOS/Extra"), identity: .ofNobody
            )]
        }
        let run = Run(rig)
        try await run.start()
        let service = try #require(run.pages.report.service)
        let snapshot = await service.snapshot()
        try #require(!snapshot.firstPassEnded && snapshot.observedThrough != nil && snapshot.notObservedSince == nil)
        #expect(await !run.pages.count().isKnown)
        rig.reads.waitingForSignatures.withLock { $0 = false }
        try await rig.advance { await service.snapshot().firstPassEnded }
        #expect(await run.pages.count().isKnown)
        await run.stop()
    }

    @Test func `a hold at midnight removes the old readers and begins just one day`() async throws {
        let rig = try RecordingRig()
        let run = Run(rig)
        try await run.start()
        try await rig.record(1, by: run.owner, count: 1)
        await run.show()
        try await run.settle()
        let source = try #require(run.now.wording?.source.sinceLook)
        try #require(source.stored != nil)
        let last = try #require(await source.state().since)
        let day = run.owner.browserSessions.edition.day
        rig.time.pageOffset.withLock { $0 = 86400 }
        #expect(await source.state().since == last)
        rig.apps.answers.withLock { $0.catalog = false }
        #expect(await !run.owner.listsChanged())
        await run.owner.tellPages()
        try await rig.wait { run.pages.report.hold == .forLists }
        #expect(source.stored == nil)
        #expect(run.lines.isEmpty && run.places.isEmpty)
        run.pages.clockChanged(woke: false)
        #expect(run.owner.browserSessions.edition.day == day + 1)
        try await run.settle()
        #expect(run.showing(.held))
        await run.stop()
    }

    @Test func `a window made in the middle gets the current notice before another report`() async throws {
        let rig = try RecordingRig()
        let first = try await rig.running()
        let run = Run(rig)
        await run.owner.start()
        try await rig.wait { run.pages.report.standing == .secondCopy }
        let sections = run.pages.sections
        let activity = sections.activity()
        let network = sections.network()
        let agents = sections.agents()
        let now = sections.now(activity)
        let glance = run.pages.makeGlance()
        let words = RecordingNotice.anotherCopy
        #expect(activity.page == .unavailable(words.line))
        #expect(network.page == .unavailable(NetworkUnavailable(title: words.title, detail: words.detail)))
        #expect(agents.page == .unavailable(AgentsUnavailable(title: words.title, detail: words.detail)))
        glance.open()
        glance.show(nil)
        now.setShown(true)
        try await rig.wait { now.vitalsBuilt > 0 }
        #expect(glance.actors == .unavailable(words.line))
        #expect(now.page.content == .unavailable(words.line))
        await run.stop()
        _ = await first.stop(.quit)
    }
}
