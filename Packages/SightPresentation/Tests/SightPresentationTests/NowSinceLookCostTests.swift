// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
import SightCore
@testable import SightExplain
import SightNet
import SightPolicy
@testable import SightPresentation
import Synchronization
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
/// Compare the heap with and without the extra book. This excludes temporary work and the fixture itself.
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
        let before = Self.held()
        func measure(since look: Date?) async throws -> Cost {
            let begun = ContinuousClock.now
            let told = try #require(
                await feed.newestLines(through: end, lastLook: look, since: source, clock: .held())
            )
            return Cost(seconds: ContinuousClock.now - begun, held: Self.held() - before, worded: told.worded)
        }
        let whole = try await measure(since: nil)
        let look = try await measure(since: Long.start.addingTimeInterval(-1))
        let again = try await measure(since: Long.start.addingTimeInterval(-1))
        let measured = try #require(await feed.wording?.allowance?.budget.measured)
        await feed.letGoOfNewestLines()
        let after = Self.held() - before
        #expect(whole.worded == count && look.worded == count && again.worded == 0)
        print("look allowance used (inputs, bytes): \(measured.inputs), \(measured.bytes)")
        print("""
        | \(count), \(isCounted ? "counted" : "looked at") | first \(whole.seconds) | look adds \(look.seconds) \
        | again \(again.seconds) | day \(whole.held) MB | look \(look.held - whole.held) MB \
        | let go \(after) MB | load \(Self.load()) |
        """)
    }

    @Test(arguments: [false, true])
    func `the look over the two working days`(heavy: Bool) async throws {
        let day = try LookDay(heavy: heavy)
        let source = day.source
        let feed = ActivityFeed.of(source, context: ActivityDemoTests.context, now: { day.end })
        let baseline = Self.held()
        let first = try #require(await feed.newestLines(
            through: day.end, lastLook: nil, since: source
        ))
        #expect(first.lines != nil)
        print("whole \(first.worded) bursts, \(Self.held() - baseline) MB, stride \(MemoryLayout<Burst>.stride)")
        for minutes in [10, 60, 240, 600] {
            let look = day.end.addingTimeInterval(-Double(minutes * 60))
            // Measure the interval from the first to the last clock read of this look. Scheduling
            // delays belong in the report, but must not decide how many inputs we get to measure.
            let timing = Mutex((start: ContinuousClock.Instant?.none, elapsed: Duration.zero))
            var clock = LookBudget.Clock.held()
            clock.now = {
                timing.withLock {
                    let now = ContinuousClock.now
                    let start = $0.start ?? now
                    $0 = (start, now - start)
                    return start
                }
            }
            let budget = LookBudget(clock: clock)
            let start = ContinuousClock.now
            let answer = try #require(await feed.newestLines(
                through: day.end, lastLook: look, since: source, budget: budget
            ))
            let elapsed = ContinuousClock.now - start
            let kept = Self.held()
            let lines = try #require(answer.lines)
            let used = budget.measured
            await feed.letGoOfNewestLines()
            let extra = Int(((kept - Self.held()) * 1_000_000).rounded())
            print("""
            working \(day.rate) \(minutes)m, inputs \(used.inputs), reserved \(used.bytes), held \(extra) B, \
            look \(timing.withLock { $0.elapsed }), total \(elapsed), unavailable \(lines.unavailable != nil)
            """)
            #expect(heavy || lines.unavailable == nil)
            #expect((lines.unavailable != nil) == budget.exhausted)
        }
    }
}
