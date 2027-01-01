// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightActorsSessions
import SightCore
import SightExplain
@testable import SightPresentation
import SightSampling
@testable import SightUI
import Synchronization
import Testing

extension RecordingPagesTests {
    @Test func `only the maker's signature gives a program the app's name on the live pages`() async throws {
        let rig = try RecordingRig()
        // These tests have no host app. Read the same files the app finds in its main bundle.
        let bundle = ActivityContext.bundled(in: GlanceOnTheSampleDay.files)
        let app = try #require(bundle.registry?.entries.first { $0.name.untrusted == "Cursor" })
        guard case let .codeSignature(team, identifier) = app.rules.first else { throw Missing.page }
        // Reader.app has the signature. The other program has only the folder name.
        rig.reads.identity.withLock {
            $0 = SigningIdentity(
                signingIdentifier: identifier, teamIdentifier: team,
                isPlatformBinary: false, isAdHoc: false, validity: .anchoredToApple
            )
        }
        rig.reads.others.withLock {
            $0 = [RecordingReads.Extra(
                key: ProcessKey(pid: 101, startMicroseconds: 10),
                path: RecordingApps.app("Cursor").program, identity: .ofNobody
            )]
        }
        let run = Run(rig, bundle: bundle)
        try await run.start()
        try await rig.record(1, by: run.owner, count: 2)
        await run.show()
        try await run.settle()
        do {
            try checkRows(run.activity, run.network, run.agents, run.glance, run.now)
        } catch {
            await run.stop()
            throw error
        }
        await run.stop()
    }

    private func checkRows(
        _ activity: ActivityFeed, _ network: NetworkFeed, _ agents: AgentsFeed,
        _ glance: GlanceActorsFeed, _ now: NowFeed
    ) throws {
        guard case let .timeline(timeline) = activity.page, case let .list(list) = network.page,
              case let .byProgram(programs) = list.card, case let .list(group) = agents.page,
              case let .listed(strip) = glance.actors, case let .listed(day) = now.page.content
        else { throw Missing.page }
        let names = ["Cursor", "A program named Cursor"]
        let lines = timeline.lines.map(\.spoken)
        let newest = try #require(day.lines).entries.compactMap { $0.line?.spoken }
        for name in names {
            #expect(lines.contains { $0.hasPrefix(name + " ") })
            #expect(newest.contains { $0.hasPrefix(name + " ") })
        }
        #expect(group.marked?.apps.map(\.name.spoken) == [names[0]])
        #expect(group.others.flatMap(\.entries).map(\.name.spoken) == [names[1]])
        #expect(strip.online?.programs.map(\.name.spoken) == names)
        for (last, name) in zip(["1", "101"], names) {
            let row = try #require(programs.rows.first { $0.name.spoken == name })
            #expect(row.lines.map(\.text.spoken) == ["203.0.113." + last])
        }
    }
}
