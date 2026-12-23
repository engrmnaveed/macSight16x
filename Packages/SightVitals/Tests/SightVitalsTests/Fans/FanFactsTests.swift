// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightVitals
import Testing

/// The limits of the Mac's fans, which the source gives as facts.
@Suite(.timeLimit(.minutes(1)))
struct FanFactsTests {
    static let both = FanFacts(fans: [
        FanFacts.Fan(index: 0, minimum: .known(2200), maximum: .known(7500)),
        FanFacts.Fan(index: 1, minimum: .known(2300), maximum: .known(8000)),
    ])

    @Test func `each fan's minimum and maximum are facts, in the order of the fans' numbers`() async throws {
        let (source, controller) = await FanSourceTests.found()
        #expect(try await source.readFacts() as? FanFacts == Self.both)
        // A stopped fan has the same limits.
        controller.replace(with: FanFixtures.stopped)
        #expect(try await source.readFacts() as? FanFacts == Self.both)
    }

    /// A limit that is missing or cannot be one is unknown, and leaves the other as it is.
    @Test func `a limit that no fan can have is unknown`() async throws {
        let (source, controller) = await FanSourceTests.found()
        for value in FanFixtures.odd {
            if case .refused = value {
                continue
            }
            controller.replace(with: FanFixtures.turning)
            controller.set("F0Mn", to: value)
            let facts = try #require(try await source.readFacts() as? FanFacts)
            #expect(facts.fans[0] == FanFacts.Fan(index: 0, minimum: .unknown(.notReported), maximum: .known(7500)))
            #expect(facts.fans[1] == Self.both.fans[1])
        }
    }

    @Test func `a minimum above the maximum makes both unknown, and one that equals it neither`() {
        let unknown = Observed<Double>.unknown(.notReported)
        #expect(FanFigures.limits(ofFan: 3, minimum: 7500, maximum: 2200)
            == FanFacts.Fan(index: 3, minimum: unknown, maximum: unknown))
        #expect(FanFigures.limits(ofFan: 3, minimum: 2200, maximum: 2200)
            == FanFacts.Fan(index: 3, minimum: .known(2200), maximum: .known(2200)))
        #expect(FanFigures.limits(ofFan: 3, minimum: 2200, maximum: 0)
            == FanFacts.Fan(index: 3, minimum: .known(2200), maximum: unknown))
        #expect(FanFigures.limits(ofFan: 3, minimum: nil, maximum: 7500)
            == FanFacts.Fan(index: 3, minimum: unknown, maximum: .known(7500)))
    }

    @Test func `a refused call is a failed read of the facts, and before an answer there is nothing to read`() async {
        let (source, controller) = await FanSourceTests.found()
        controller.refuse(calls: .refused(5))
        await #expect(throws: SampleFailure.readFailed) { try await source.readFacts() }
        controller.refuse()

        let asked = controller.asked.blocks.count
        let unasked = FanSource(open: controller.open)
        await #expect(throws: SampleFailure.readFailed) { try await unasked.readFacts() }
        #expect(controller.asked.blocks.count == asked)
    }

    @Test func `demo mode can load them`() throws {
        let decoded = try Coding.decode(FanFacts.self, fromJSON: #"""
        {"fans": [{"index": 0, "minimum": {"known": 2200}, "maximum": {"unknown": "notReported"}}]}
        """#)
        #expect(decoded == FanFacts(fans: [
            FanFacts.Fan(index: 0, minimum: .known(2200), maximum: .unknown(.notReported)),
        ]))
    }
}
