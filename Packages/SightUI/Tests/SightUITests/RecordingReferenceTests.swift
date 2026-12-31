// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightUI
import SwiftUI
import Testing

@MainActor
struct RecordingReferenceTests {
    @Test(.enabled(if: ReferenceImages.runs), arguments: [ColorScheme.light, .dark])
    func held(_ scheme: ColorScheme) throws {
        let notice = "Sight isn't recording new connections. It still can't use the new list of browsers. "
            + "Recording may not resume on its own."
        let actors = notice + " An agent is running that isn't listed."
        let live = GlanceStatus(sentence: "Vitals are live.", detail: nil)
        let activity = ActivityTimeline(
            lines: ActivitySamples.lines, now: ActivitySamples.timeline.now, depth: .glance,
            notes: [notice], mayHaveMissed: true
        )
        try ReferenceImages.check(
            "activity-held",
            image: WindowCheck.image(of: ActivityPreviewContent.content(.timeline(activity)), scheme: scheme),
            scheme: scheme
        )
        let network = NetworkList(
            headline: NetworkSamples.dayList().headline, notes: [notice], card: NetworkSamples.dayList().card
        )
        try ReferenceImages.check(
            "network-held",
            image: WindowCheck.image(of: NetworkPreviewContent.content(.list(network)), scheme: scheme),
            scheme: scheme
        )
        let known = AgentsSamples.list.agents.map {
            AgentRow(id: $0.id, kind: $0.kind, name: $0.name, project: $0.project)
        }
        let list = AgentsList(status: "", agents: known, notice: actors)
        try ReferenceImages.check(
            "agents-held", image: WindowCheck.image(of: AgentsPreviewContent.content(.list(list)), scheme: scheme),
            scheme: scheme
        )
        let rows = NowSamples.rows.map {
            NowActorRow(id: $0.id, kind: $0.kind, name: $0.name, project: $0.project, length: $0.length)
        }
        let day = NowDay(actors: NowActorList(heading: .working, rows: rows), notice: actors)
        let now = NowPreviewContent.content(.init(page: NowPage(status: live, content: .listed(day))))
        try ReferenceImages.check("now-held", image: WindowCheck.image(of: now, scheme: scheme), scheme: scheme)
        let runs = GlanceActorsSamples.rows.map {
            GlanceActorRow(id: $0.id, kind: $0.kind, name: $0.name, project: $0.project)
        }
        let glance = GlanceActorList(heading: .active, rows: runs, notice: actors)
        let strip = GlanceActorsPreviewContent.content(.init(status: live, actors: .listed(glance)))
        try ReferenceImages.check("glance-held", image: ReferenceImages.render(strip, scheme: scheme), scheme: scheme)
    }

    @Test(.enabled(if: ReferenceImages.runs), arguments: [ColorScheme.light, .dark])
    func clearing(_ scheme: ColorScheme) throws {
        let sample = SessionSamples.page
        let page = AgentSessionPage(
            id: sample.id, header: sample.header, notReadAgain: nil,
            notice: "Today's connections can't be shown yet. Sight is clearing stored data first."
        )
        let image = try WindowCheck.image(of: SessionPreviewContent.content(page), scheme: scheme)
        try ReferenceImages.check("session-clearing", image: image, scheme: scheme)
    }
}
