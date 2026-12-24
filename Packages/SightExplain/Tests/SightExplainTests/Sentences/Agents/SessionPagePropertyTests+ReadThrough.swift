// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// The page beside the Agents list it opens from, while the connections are behind.
extension SessionPagePropertyTests {
    /// How far the connections were read when the two are asked for, in seconds less than that moment.
    enum Reading: Hashable, CaseIterable {
        case upToNow
        case underTheLimit
        case atTheLimit
        case pastTheLimit
        case anHourLess
        /// Only through a time before the day began.
        case beforeTheDay
        /// The source gives no watermark.
        case never

        /// How far that is, or `nil` for never.
        func through(at moment: Date, dayStart: Date) -> Date? {
            switch self {
            case .upToNow: moment
            case .underTheLimit: moment.addingTimeInterval(-119)
            case .atTheLimit: moment.addingTimeInterval(-120)
            case .pastTheLimit: moment.addingTimeInterval(-121)
            case .anHourLess: moment.addingTimeInterval(-3600)
            case .beforeTheDay: dayStart.addingTimeInterval(-1)
            case .never: nil
            }
        }
    }

    /// The inputs as a source gives them that has read its connections through a moment, or never.
    static func inputs(_ inputs: [BurstGrouper.Input], readThrough through: Date?) -> [BurstGrouper.Input] {
        let others = inputs.filter { input in
            if case .watermark = input {
                false
            } else {
                true
            }
        }
        guard let through else { return others }
        return others + [.watermark(Watermark(connections: .known(through), processes: .known(through), now: through))]
    }

    /// Whether a session's time goes on for more than two minutes past what was read, at a moment: the rule stated
    /// again. With nothing read at all, whether any of its time has passed.
    static func isBehind(_ session: Generated, through: Date?, at moment: Date) -> Bool {
        let start = max(session.day.start, session.life.start.firstSeen)
        let end = min(session.life.foundGone ?? moment, moment)
        guard end > start else { return false }
        return through.map { end > $0.addingTimeInterval(120) } ?? true
    }

    /// Whatever was read, the page says of the session what its row did, figure by figure and as surely, and where the
    /// one has a line that says why it says "at least", so has the other, in the same words.
    @Test func `the page and the row agree, and both have the line, however far the connections were read`() throws {
        var reached: [Reading: Set<Bool>] = [:]
        for session in try Self.sessions(limits: .standard) {
            let start = session.day.start
            let latest = session.inputs.compactMap(\.moment).max() ?? start
            // Late enough that a session of the day has run past the limit, whatever is read.
            let moment = max(latest, start).addingTimeInterval(600)
            for reading in Reading.allCases {
                let through = reading.through(at: moment, dayStart: start)
                let inputs = Self.inputs(session.inputs, readThrough: through)
                let day = Ledgers.day(
                    inputs,
                    start: start.timeIntervalSince(Clock.start),
                    scope: session.day.scope,
                    at: moment.timeIntervalSince(Clock.start)
                )
                let today = ActorsToday(Self.inputsOfTheDay(inputs, start: start), dayStart: start, at: moment)
                let page = try SessionSummary(
                    day, of: session.subject, commands: Figure(exactly: 0), knowing: .everything
                )
                let row = try #require(today.totals(of: session.subject, during: session.life))
                let seed = "seed \(session.seed), \(reading)"
                #expect(page.services == row.services, "\(seed)")
                #expect(page.newServices == row.newServices, "\(seed)")
                #expect(page.addresses == row.addresses, "\(seed)")
                #expect(page.connections == row.connections, "\(seed)")
                #expect(page.sent == row.sent, "\(seed)")

                let isBehind = Self.isBehind(session, through: through, at: moment)
                let pageLine = Sentence.connectionsBehind(day, context: Sessions.context)
                let listLine = Sentence.connectionsBehind(today, context: Sessions.context)
                #expect((pageLine != nil) == isBehind, "\(seed)")
                #expect(!isBehind || pageLine == listLine, "\(seed)")
                if isBehind {
                    let counts = [page.services.exact, page.newServices.exact, page.addresses.exact]
                    #expect(counts.allSatisfy { $0 == nil } && page.sent.exact == nil, "\(seed)")
                }
                reached[reading, default: []].insert(isBehind)
            }
        }
        if BurstGrouperPropertyTests.count >= 100 {
            for reading in [Reading.upToNow, .underTheLimit, .atTheLimit] {
                #expect(reached[reading] == [false], "\(reading)")
            }
            for reading in [Reading.pastTheLimit, .anHourLess, .beforeTheDay, .never] {
                #expect(reached[reading]?.contains(true) == true, "\(reading)")
            }
        }
    }
}
