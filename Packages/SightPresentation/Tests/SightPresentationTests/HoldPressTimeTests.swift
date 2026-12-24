// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightPresentation
import Testing

/// When a press in the hold prompt's window was made (docs/engineering/views.md §12.12): by its click where it has one,
/// and otherwise no later than the app can tell.
struct HoldPressTimeTests {
    /// What happens in the window and on the main thread, each at a reading of the clock.
    enum Step: Sendable {
        /// The button went down at a reading, by its event.
        case down(TimeInterval)
        case release
        /// The main thread waits from one reading to another.
        case waits(TimeInterval, until: TimeInterval)
    }

    struct Case: Sendable, CustomTestStringConvertible {
        let what: String
        let steps: [Step]
        let handled: TimeInterval
        /// When the press was made.
        let made: TimeInterval

        var testDescription: String {
            what
        }
    }

    /// The window is on its way to the screen at 100.
    static let clicks: [Case] = [
        Case(
            what: "a click handled at once",
            steps: [.waits(100.1, until: 102), .down(102), .release], handled: 102, made: 102
        ),
        Case(
            what: "a click that waited while the main thread was busy",
            steps: [.waits(100.1, until: 100.15), .down(100.2), .release], handled: 101, made: 100.2
        ),
        Case(
            what: "a button held down over many turns",
            steps: [.waits(100.1, until: 100.2), .down(100.2), .waits(100.3, until: 104), .release],
            handled: 104, made: 100.2
        ),
        Case(
            what: "a control that acts a turn after the button went up, with no rest between",
            steps: [.waits(100.1, until: 100.2), .down(100.2), .release, .waits(101, until: 101.004)],
            handled: 101.004, made: 100.2
        ),
        Case(
            what: "a control that acts before the window is told that the button went up",
            steps: [.waits(100.1, until: 100.2), .down(100.2), .waits(100.3, until: 103)], handled: 103.1, made: 100.2
        ),
        Case(
            what: "the second of two clicks",
            steps: [.waits(100.1, until: 100.2), .down(100.2), .release, .down(100.5), .release],
            handled: 101, made: 100.5
        ),
    ]

    static let others: [Case] = [
        Case(
            what: "a press with no click, after a rest",
            steps: [.waits(100.1, until: 102)], handled: 102.01, made: 102
        ),
        Case(
            what: "a press with no click, with no rest since the window came",
            steps: [], handled: 101.5, made: 100
        ),
        Case(
            what: "a press with no click, after a wait too short to be a rest",
            steps: [.waits(100.1, until: 100.2), .waits(101.2, until: 101.2049)], handled: 101.3, made: 100.2
        ),
        Case(
            what: "a press with no click, long after a click that a rest has ended",
            steps: [.down(100.2), .release, .waits(100.3, until: 103)], handled: 103, made: 103
        ),
        Case(
            what: "an event with no time",
            steps: [.waits(100.1, until: 100.4), .down(0), .release], handled: 101, made: 100.4
        ),
        Case(
            what: "an event with a time that is still to come",
            steps: [.waits(100.1, until: 100.4), .down(105), .release], handled: 101, made: 100.4
        ),
        Case(
            what: "an event with no number for a time",
            steps: [.waits(100.1, until: 100.4), .down(.nan), .release], handled: 101, made: 100.4
        ),
    ]

    @Test(arguments: clicks + others)
    func `a press is as old as its click, or as it can be`(_ sample: Case) {
        var time = HoldPressTime(at: 100)
        for step in sample.steps {
            switch step {
            case let .down(moment):
                time.buttonWentDown(at: moment)
            case .release:
                time.buttonWentUp()
            case let .waits(start, end):
                time.threadWaits(at: start)
                time.threadWoke(at: end)
            }
        }
        let age = Int64(((sample.handled - sample.made) * 1_000_000).rounded())
        // Rounded up, by a microsecond at most.
        #expect((age ... age + 1).contains(time.age(at: sample.handled)))
    }

    /// The person's second is never shortened by a clock that goes wrong.
    @Test(arguments: [TimeInterval.infinity, .greatestFiniteMagnitude])
    func `an age no number holds is the oldest there is`(_ now: TimeInterval) {
        #expect(HoldPressTime(at: 100).age(at: now) == .max)
    }

    @Test func `no press is younger than now`() {
        #expect(HoldPressTime(at: 100).age(at: 90) == 0)
    }

    @Test func `a thread that wakes without having waited has not rested`() {
        var time = HoldPressTime(at: 100)
        time.threadWoke(at: 105)
        #expect(time.age(at: 106) == 6_000_000)
    }
}
