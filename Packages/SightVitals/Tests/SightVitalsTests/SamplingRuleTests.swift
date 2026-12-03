// SPDX-License-Identifier: Apache-2.0

@testable import SightVitals
import Testing

struct SamplingRuleTests {
    @Test func `the standard rule is one second while watched and five otherwise`() {
        #expect(SamplingRule.standard.interval(isWatched: true) == .seconds(1))
        #expect(SamplingRule.standard.interval(isWatched: false) == .seconds(5))
    }

    struct Case: Sendable, CustomTestStringConvertible {
        let watched: Duration
        let otherwise: Duration?
        let expectedWatched: Duration
        let expectedOtherwise: Duration?
        var testDescription: String {
            "\(watched), \(otherwise.map { "\($0)" } ?? "never")"
        }
    }

    @Test(arguments: [
        // A source may ask for a slower rule.
        Case(watched: .seconds(5), otherwise: nil, expectedWatched: .seconds(5), expectedOtherwise: nil),
        Case(
            watched: .seconds(2),
            otherwise: .seconds(15),
            expectedWatched: .seconds(2),
            expectedOtherwise: .seconds(15)
        ),
        // Intervals are whole seconds, rounded up.
        Case(
            watched: .milliseconds(1500),
            otherwise: .milliseconds(5001),
            expectedWatched: .seconds(2),
            expectedOtherwise: .seconds(6)
        ),
        // Never faster than the standard rule.
        Case(
            watched: .milliseconds(200),
            otherwise: .seconds(1),
            expectedWatched: .seconds(1),
            expectedOtherwise: .seconds(5)
        ),
        Case(watched: .zero, otherwise: .seconds(-3), expectedWatched: .seconds(1), expectedOtherwise: .seconds(5)),
        // Never faster while nobody looks than while someone does.
        Case(
            watched: .seconds(10),
            otherwise: .seconds(5),
            expectedWatched: .seconds(10),
            expectedOtherwise: .seconds(10)
        ),
    ])
    func `a rule is whole seconds and never faster than the standard`(rule: Case) {
        let made = SamplingRule(whileWatched: rule.watched, otherwise: rule.otherwise)
        #expect(made.whileWatched == rule.expectedWatched)
        #expect(made.otherwise == rule.expectedOtherwise)
    }

    @Test func `decoding applies the same limits`() throws {
        let decoded = try Coding.decode(SamplingRule.self, fromJSON: #"{"whileWatched":[0,500000000000000000]}"#)
        #expect(decoded == SamplingRule(whileWatched: .seconds(1), otherwise: nil))
        #expect(decoded.interval(isWatched: false) == nil)
    }

    @Test func `intervals are capped at an hour, however long the duration`() {
        let rule = SamplingRule(whileWatched: .seconds(Int64.max), otherwise: .seconds(Int64.max))
        #expect(rule.whileWatched == .seconds(3600))
        #expect(rule.otherwise == .seconds(3600))
        let negative = SamplingRule(whileWatched: .seconds(Int64.min), otherwise: .seconds(Int64.min))
        #expect(negative == .standard)
    }

    /// A duration codes as the two halves of its count of attoseconds, so coded data can hold one far longer than
    /// `Int64.max` seconds, where `Duration.components` would trap.
    @Test(arguments: [
        (#"[9223372036854775807,18446744073709551615]"#, Duration.seconds(3600)),
        (#"[-9223372036854775808,0]"#, Duration.seconds(1)),
    ])
    func `a crafted duration in coded data cannot overflow a rule`(duration: String, expected: Duration) throws {
        let text = #"{"whileWatched":\#(duration),"otherwise":\#(duration)}"#
        let decoded = try Coding.decode(SamplingRule.self, fromJSON: text)
        #expect(decoded.whileWatched == expected)
        #expect(decoded.otherwise == max(expected, .seconds(5)))

        var schedule = SamplingSchedule()
        schedule.set("crafted", rule: decoded, isActive: true, isWatched: true, at: .seconds(Int64.max / 2))
        #expect(schedule.nextWake() != nil)
    }

    @Test(arguments: [SamplingRule.standard, SamplingRule(whileWatched: .seconds(5), otherwise: nil)])
    func `a rule survives coding`(rule: SamplingRule) throws {
        #expect(try Coding.throughJSON(rule) == rule)
        #expect(try Coding.throughPropertyList(rule) == rule)
    }
}
