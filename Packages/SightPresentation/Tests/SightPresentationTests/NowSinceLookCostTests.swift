// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
import SightCore
@testable import SightExplain
import SightNet
import SightPolicy
@testable import SightPresentation
import Testing

/// Measures what the Now page's lines cost on a long day, and those since the last look on top of them, by the clock
/// and in memory (docs/engineering/views.md §16.5). It is only meaningful in a release build, so it runs only when
/// asked for:
///
///     SIGHT_MEASURE=now swift test -c release -Xswiftc -enable-testing -Xswiftc -DDEBUG \
///         --package-path Packages/SightPresentation --filter NowSinceLookCostTests
///
/// The other suites read the samples of `SightUI`, which only a build with `DEBUG` has.
///
/// The look is at the day's start, which is the worst it can be, and every connection is a line of its own. Memory is
/// what the process holds after a read less what it held before the first, so it has no part of a peak, and none of
/// what the source itself keeps of the day.
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["SIGHT_MEASURE"] == "now"))
@MainActor
struct NowSinceLookCostTests {
    /// A made-up day of connections, spread evenly up to 23:00: one an hour for each program, each to a place of its
    /// own, so that no two share a line.
    struct Long {
        static let start = ActivityDemoTests.scenario.dayStart
        static let end = start.addingTimeInterval(23 * 3600)

        let inputs: [BurstGrouper.Input]

        init(_ count: Int, isCounted: Bool) throws {
            let programs = try (0 ..< max(1, count / 23)).map { number in
                try Subject(
                    id: ActorID(rawValue: UUID()), session: nil, kind: .program,
                    name: .observed(ObservedString("Example \(number)")),
                    basis: .init(strength: .observed, rule: nil, sessionRootRunning: nil)
                )
            }
            let coverage = (isCounted ? ProviderCapabilities.demo : .sampling).coverage
            let step = 23.0 * 3600 / Double(count)
            inputs = try (0 ..< count).map { number in
                let first = Self.start.addingTimeInterval(Double(number) * step)
                let address = InternetAddress.ipv6(high: 0x2001_0DB8_0000_0000, low: UInt64(number + 1))
                return try BurstGrouper.Input.connection(ConnectionActivity(
                    id: ConnectionID(rawValue: UUID()), subject: programs[number % programs.count],
                    tool: .subjectItself, destination: Self.place(number, address, isNamed: isCounted),
                    remote: .known(Endpoint(address: address, port: 443)), direction: .known(.outbound),
                    bytes: isCounted ? .known(ByteCounts(sent: 100, received: 900)) : .unknown(.notCovered),
                    firstSeen: first, firstSeenIsStart: isCounted, lastSeen: first.addingTimeInterval(1),
                    end: ConnectionEnd(time: first.addingTimeInterval(1), isExact: isCounted),
                    firstContact: ConnectionActivity.FirstContact(
                        forActor: .unknown(.notCovered), forMac: .unknown(.notCovered)
                    ),
                    verdict: nil, reason: nil, hold: nil, coverage: coverage,
                    interval: isCounted ? nil : .seconds(5)
                ))
            }
        }

        private static func place(_ number: Int, _ address: InternetAddress, isNamed: Bool) throws -> Destination {
            guard isNamed else {
                return Destination(
                    naming: .address(address, nameUnknown: .notCovered), claim: nil, category: nil, ownerKnown: false
                )
            }
            let name = ServiceName(validated: ObservedString("Service \(number)"))
            return try Destination(
                naming: .service(ServiceKey("service-\(number)"), name: name, host: .unknown(.notReported)),
                claim: nil, category: nil, ownerKnown: false
            )
        }
    }

    /// One read: how long it took, what is held after it in megabytes, and how many bursts were worded for it.
    struct Cost {
        let seconds: Duration
        let held: Double
        let worded: Int
    }

    /// What the process holds, in megabytes.
    static func held() -> Double {
        var statistics = malloc_statistics_t()
        malloc_zone_statistics(nil, &statistics)
        return Double(statistics.size_in_use) / 1_000_000
    }

    static func load() -> Double {
        var loads = [0.0]
        return getloadavg(&loads, 1) == 1 ? loads[0] : -1
    }

    @Test(arguments: [250, 1000, 2000], [false, true])
    func `the lines since a look at the day's start`(count: Int, isCounted: Bool) async throws {
        let day = try Long(count, isCounted: isCounted)
        let coverage: DayCoverage = isCounted ? .names(.exact) : .looks
        let (inputs, end) = (day.inputs, Long.end)
        let read = BurstGrouper.Input.watermark(
            Watermark(connections: .known(end), processes: .known(end), now: end)
        )
        let source = DaySource.telling(coverage: coverage) { position, _ in
            DayTelling(
                inputs: LedgerInputs(
                    of: NetworkDay.book(), after: position, mark: 1, inputs: (position == nil ? inputs : []) + [read],
                    coverage
                ),
                begun: [], coverage: coverage
            )
        }
        let feed = ActivityFeed.of(source, context: ActivityDemoTests.context, now: { end })
        let agents = ActorsLedger(dayStart: Long.start)
        let before = Self.held()
        func measure(since look: Date?) async throws -> Cost {
            let begun = ContinuousClock.now
            let told = try #require(
                await feed.newestLines(through: end, lastLook: look, agents: agents, since: source)
            )
            return Cost(seconds: ContinuousClock.now - begun, held: Self.held() - before, worded: told.worded)
        }
        let whole = try await measure(since: nil)
        let look = try await measure(since: Long.start.addingTimeInterval(-1))
        let again = try await measure(since: Long.start.addingTimeInterval(-1))
        await feed.letGoOfNewestLines()
        let after = Self.held() - before
        let measured = try #require(await feed.wording?.allowance?.budget.measured)
        #expect(whole.worded == count && look.worded == (count == 250 ? count : 0) && again.worded == 0)
        print("look allowance used (time, inputs, bytes): \(measured)")
        print("""
        | \(count), \(isCounted ? "counted" : "looked at") | first \(whole.seconds) | look adds \(look.seconds) \
        | again \(again.seconds) | day \(whole.held) MB | look \(look.held - whole.held) MB \
        | let go \(after) MB | load \(Self.load()) |
        """)
    }
}
