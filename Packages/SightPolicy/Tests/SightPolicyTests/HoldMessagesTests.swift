// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// What travels between the filter and the app, or is stored, comes back as it was.
@Suite("Hold messages")
struct HoldMessagesTests {
    private func expectRoundTrip(_ value: some Codable & Equatable) throws {
        #expect(try Coding.throughJSON(value) == value)
        #expect(try Coding.throughPropertyList(value) == value)
    }

    @Test func `a request, an answer, a reply and a change survive coding`() throws {
        var bench = HoldBench()
        let amounts: [HoldAmount] = [
            .atStart, .midFlow(alreadySent: 0, attempted: .known(.max)),
            .midFlow(alreadySent: 4096, attempted: .unknown(.notReported)),
        ]
        for (index, amount) in amounts.enumerated() {
            let rule = index == 0 ? nil : RuleID(rawValue: Fixture.id(7))
            let held = bench.flow(to: Fixture.named("h\(index).example"), rule: rule, amount: amount)
            try expectRoundTrip(#require(bench.hold(held).request))
        }
        for choice in [HoldChoice.allowForSession, .addToScope] {
            try expectRoundTrip(#require(bench.change(choice)))
        }
        let other = bench.flow(Holder.session(2), to: Fixture.named("h0.example"))
        bench.hold(other)
        let prompt = try #require(bench.queue.prompt)
        #expect(prompt.drawn == prompt.flows + [other.flow])
        let hold = prompt.hold
        let answers: [HoldResolution.Answer] = try [
            .keepStopped, .allowOnce(prompt.flows), .allowForSession(bench.grant()), .addToScope,
        ]
        for answer in answers {
            let resolution = HoldResolution(prompt, answer: answer)
            #expect(resolution == HoldResolution(hold: hold, drawn: prompt.drawn, answer: answer))
            try expectRoundTrip(resolution)
        }
        #expect(answers.map(\.choice) == HoldChoice.allCases)
        try expectRoundTrip(bench.answer(hold, .keepStopped))
        try expectRoundTrip(#require(bench.hold(bench.flow(to: Fixture.named("h0.example"))).keptStop))
    }

    @Test func `a reply that leaves flows waiting survives coding, and so does what can be seen`() throws {
        var bench = HoldBench()
        let hold = try bench.wait(bench.flow())
        let drawn = try #require(bench.queue.prompt?.flows)
        bench.hold(bench.flow(amount: .midFlow(alreadySent: 1, attempted: .known(2))))
        let reply = bench.answer(hold, .allowOnce(drawn))
        #expect(reply.left.count == 1)
        try expectRoundTrip(reply)
        for sight in PromptSight.allCases {
            try expectRoundTrip([sight])
        }
    }

    @Test(arguments: HoldEnding.samples)
    func `a review item survives coding, kept and not kept`(_ ending: HoldEnding) throws {
        try expectRoundTrip(ReviewItemTests.item(ReviewItemTests.held(), ending))
        try expectRoundTrip(ReviewItemTests.item(
            ReviewItemTests.held(.app(signature: Holder.app), isBrowser: true), ending
        ))
    }
}
