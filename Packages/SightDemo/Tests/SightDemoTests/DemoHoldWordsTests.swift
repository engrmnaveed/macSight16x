// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightDemo
import SightExplain
import SightPolicy
import Testing

/// The words of the sample day's one prompt (`HoldText`), from the day's own queue, activity and policy, against the
/// copy guide's "The hold, in full" (§8). `CopyGuideHoldTests` in SightExplain has the words themselves; this has that
/// the demo gives them what they need.
struct DemoHoldWordsTests {
    /// The words of the prompt six seconds into the hold.
    static func text() throws -> HoldText {
        let review = try SampleDayReview.make()
        let activity = try Activity.make()
        let prompt = try DemoHoldTests.prompt(review)
        let records = Activity.records(activity.inputs(through: DemoHoldTests.asked))
        let record = try #require(records.last { $0.id == prompt.first.flow })
        guard case let .session(session) = prompt.first.key.actor else { throw ActivityTestFailure.noProcess }
        let actor = try #require(Day.scenario.actor(of: session.root.process))
        return try HoldText(
            HoldPromptFacts(
                prompt: prompt,
                subject: record.subject,
                tool: record.tool,
                project: .known(#require(actor.project)),
                decision: #require(SampleDayPolicy.make().decision(of: prompt.first.flow, through: DemoHoldTests.asked))
            ),
            compiler: review.compiler,
            knowledgeBase: activity.knowledgeBase,
            context: Activity.context
        )
    }

    @Test func `who, what and where are the guide's`() throws {
        let text = try Self.text()
        let who = [text.who.name, text.who.project, text.who.tool].compactMap { $0?.reading(.styled).text }
        #expect(try who == CopyGuide.line(after: "- Who:")
            .replacingOccurrences(of: "`", with: "").components(separatedBy: " · "))
        #expect(try CopyGuide.line(after: "- Sentence:") == "\"\(text.sentence.text)\" (C1, A4)")
        let caption = try #require(text.place.caption)
        #expect(try CopyGuide.line(after: "- Where:") == "`\(text.place.name.text)` — \"\(caption.text)\"")
        #expect(text.place.service == nil)
        #expect(text.waiting.isEmpty)
        #expect(text.limit == nil)
    }

    /// The Where row says already that the place is new for this Mac. So the prompt's third line is that it is new for
    /// this agent, which is the stronger, and the guide's third is with every signal in the details.
    @Test func `why it was held is the guide's first two and that it is new for this agent`() throws {
        let text = try Self.text()
        let guide = try DemoPolicyDecisionTests.guideSignals()
        try #require(guide.count == 3)
        #expect(text.why.map(\.sentence.text) == [guide[0].words, guide[1].words, "New for this agent"])
        #expect(text.why.map(\.strengthWord) == ["Strong", "Medium", "Medium"])
        #expect(text.details.signals.map(\.sentence.text)
            == [guide[0].words, guide[1].words, "New for this agent", guide[2].words])
    }

    @Test func `what each answer does is the guide's`() throws {
        let text = try Self.text()
        let guide = try CopyGuide.table(after: "**The hold choices**")
        #expect(text.choices.map { [$0.label.text, $0.consequence.text] } == guide.map { Array($0.prefix(2)) })
        #expect(text.scopeStep?.sentence.text == "Adds files.drop.example to Claude Code's scope for acme-api.")
        #expect(text.pause?.text == "Pause Claude Code")
    }
}
