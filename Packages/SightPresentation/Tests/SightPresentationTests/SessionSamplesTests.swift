// SPDX-License-Identifier: Apache-2.0

import SightDemo
import SightExplain
@testable import SightPresentation
@testable import SightUI
import Testing

/// The samples a session's page is drawn and read from, against what the app makes of the same sample day, so that a
/// picture or a pinned reading cannot show what the app does not say (views.md §14.8). Only the header has a maker so
/// far, the Agents list's; the rest of the page is compared once its own exists.
@MainActor
struct SessionSamplesTests {
    @Test func `the header's name, project and state are the ones the list gives, drawn and read`() async throws {
        let row = try #require(try await AgentsDay.list(AgentsDay.page()).agents.first)
        let header = SessionSamples.header
        #expect(header.name == row.name)
        #expect(header.project == row.project)
        #expect(header.state == row.state)
        // What VoiceOver reads is made of these, in the order drawn.
        let words = [row.name.spoken, "Agent", row.project?.spoken, row.state?.spoken].compactMap(\.self)
        #expect(SessionSpoken.header(header).label == words.joined(separator: ", "))
    }

    @Test func `the line of the page read less far than now is what the app says of such a day`() {
        let context = SentenceContext(
            reserved: ActivityDemoTests.context.reserved,
            suffixes: ActivityDemoTests.suffixes,
            formatter: FixedRendering.formatter
        )
        let read = Watermark(
            connections: .known(SessionSamples.time(9, 59)), processes: .known(SessionSamples.now),
            now: SessionSamples.now
        )
        let today = ActorsToday([.watermark(read)], dayStart: SessionSamples.time(0, 0), at: SessionSamples.now)
        #expect(SessionSamples.behind.notice != nil)
        #expect(SessionSamples.behind.notice == Sentence.connectionsBehind(today, context: context)?.text)
    }

    @Test func `the Agents list's samples give each agent's name, state and project as the list does`() async throws {
        let made = try await AgentsDay.list(AgentsDay.page()).agents
        let samples = [AgentsSamples.claudeCode, AgentsSamples.cursor, AgentsSamples.codex]
        #expect(samples.map(\.name) == made.map(\.name))
        #expect(samples.map(\.state) == made.map(\.state))
        #expect(samples.map(\.project) == made.map(\.project))
    }
}
