// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import Testing

/// What a page says beside a day of what its source of connections is doing now (`Sentence.observing(_:now:context:)`).
struct SentenceObserverStateTests {
    typealias Activity = ObserverState.Activity

    static let now = SampleTime.now

    static func text(
        _ activity: Activity,
        since: Date? = nil,
        notRead: Observed<UInt32> = .known(0),
        context: SentenceContext = Formats24.context
    ) -> String? {
        let state = ObserverState(activity, since: since, processesNotRead: notRead)
        return Sentence.observing(state, now: now, context: context)?.text
    }

    /// Each state's words with the moment of its latest finished look, and with none.
    struct Words: Sendable, CustomTestStringConvertible {
        let activity: Activity
        let since: String?
        let without: String?

        var testDescription: String {
            "\(activity)"
        }

        static let all = [
            Words(
                activity: .off,
                since: "Sight isn't looking right now, so anything since 10:01 may be missing here.",
                without: "Sight isn't looking right now, so this may not be everything."
            ),
            Words(
                activity: .stuck,
                since: "Sight's look is taking longer than it should, so anything since 10:01 may be missing here.",
                without: "Sight's look is taking longer than it should, so this may not be everything."
            ),
            Words(
                activity: .behind,
                since: "Sight's look is late, so anything since 10:01 may be missing here.",
                without: "Sight's look is late, so this may not be everything."
            ),
            Words(
                activity: .notObserving,
                since: "Sight couldn't see what's running when it last looked, "
                    + "so anything since 10:01 may be missing here.",
                without: "Sight couldn't see what's running when it last looked, so this may not be everything."
            ),
            // A look that stopped at a limit did finish, and nothing was seen at all before a first one: neither has a
            // time after which something may be missing.
            Words(
                activity: .behindCap,
                since: "Sight stopped its latest look at the most it reads at once, so this may not be everything.",
                without: "Sight stopped its latest look at the most it reads at once, so this may not be everything."
            ),
            Words(
                activity: .starting,
                since: "Sight has just started looking, so this may not be everything yet.",
                without: "Sight has just started looking, so this may not be everything yet."
            ),
            Words(activity: .observing, since: nil, without: nil),
        ]
    }

    @Test(arguments: Words.all)
    func `each state has its words, and a source that looks when it should has none`(_ words: Words) {
        #expect(Self.text(words.activity, since: SampleTime.at(10, 1, 12)) == words.since)
        #expect(Self.text(words.activity) == words.without)
    }

    @Test func `every state is told, and no two alike`() {
        #expect(Set(Words.all.map(\.activity)) == Set(Activity.allCases))
        let told = Activity.allCases.filter { $0 != .observing }
        for since in [nil, SampleTime.at(10, 1)] {
            #expect(Set(told.compactMap { Self.text($0, since: since) }).count == told.count)
        }
    }

    /// The states whose words give the time.
    static let timed: [Activity] = [.off, .stuck, .behind, .notObserving]

    @Test(arguments: timed)
    func `the time is the formatter's, and another day reads as another day`(_ activity: Activity) throws {
        let clock = Formats.formatter.clockTime(SampleTime.at(9, 40))
        let american = SentenceContext(
            reserved: Registry.reserved, suffixes: Suffixes.bundled, formatter: Formats.formatter
        )
        let today = try #require(Self.text(activity, since: SampleTime.at(9, 40), context: american))
        #expect(today.hasSuffix(", so anything since \(clock) may be missing here."))
        // The Mac slept, or a look has not come back since the evening before.
        let yesterday = try #require(Self.text(activity, since: SampleTime.at(23, 58) - 86400))
        #expect(yesterday.hasSuffix(", so anything since yesterday at 23:58 may be missing here."))
        let older = try #require(Self.text(activity, since: SampleTime.at(23, 58) - 3 * 86400))
        #expect(older.hasSuffix(", so anything since 6 Dec at 23:58 may be missing here."))
    }

    /// The Mac's clock was put back, or the time is none: when Sight last looked is then not known.
    @Test(arguments: timed)
    func `a time that cannot be right is not said`(_ activity: Activity) {
        let ahead = [Self.now + 1, Self.now + 86400, .distantFuture]
        for since in ahead + [Date(timeIntervalSince1970: .nan), .distantPast] {
            #expect(Self.text(activity, since: since) == Self.text(activity))
        }
        #expect(Self.text(activity, since: Self.now)?.contains("since 10:02") == true)
    }

    /// A look sees what is there as it looks. So no state says that anything was missed, or that there was nothing. A
    /// Mac that wakes reads as a late look, and never as a time in which Sight was not running (decision #187).
    @Test(arguments: Activity.allCases)
    func `no state claims more than a look can know`(_ activity: Activity) {
        let claims = [
            "missed", "nothing", "none", "no ", "quiet", "wasn't running", "isn't running", "not running", "asleep",
            "slept", "record", "stored", "protect", "network visibility", "sent", "received",
        ]
        for text in [nil, SampleTime.at(10, 1)].compactMap({ Self.text(activity, since: $0) }) {
            #expect(text.contains(", so ") && text.contains(" may "))
            for claim in claims {
                #expect(!text.localizedCaseInsensitiveContains(claim), "\(claim)")
            }
        }
    }

    /// How many programs could not be read has a row of its own (`../decisions.md` #33).
    @Test(arguments: Activity.allCases)
    func `the words do not go by how many programs could not be read`(_ activity: Activity) {
        for notRead in [Observed<UInt32>.known(214), .unknown(.notReported)] {
            #expect(Self.text(activity, notRead: notRead) == Self.text(activity))
        }
    }
}
