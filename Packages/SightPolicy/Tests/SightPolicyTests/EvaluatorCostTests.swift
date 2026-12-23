// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// Measures what deciding one flow costs, signals and all, and what making an evaluator costs. It is only meaningful in
/// a release build, so it runs only when asked for:
///
///     SIGHT_MEASURE=policy swift test -c release -Xswiftc -enable-testing \
///         --package-path Packages/SightPolicy --filter EvaluatorCostTests
///
/// The results are printed; the figures in docs/engineering/policy-engine.md §8.6 come from this test.
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["SIGHT_MEASURE"] == "policy"))
struct EvaluatorCostTests {
    /// A guard against slowdowns, in microseconds, not a target met: the test fails if the 99th percentile of the least
    /// times (`Times.least`) on the stated large policy passes it. That figure lies close under it, and by every single
    /// decision the 99th percentile is above it, so on a busy Mac a run may fail by chance: repeat it alone before
    /// looking for a cause. No ordinary build can fail by it, since the suite runs only when a measure is asked for.
    static let slowdownBound = 20.0

    struct Asked {
        let flow: FlowKey
        let facts: SignalFacts
    }

    // MARK: The stated large policy

    static func large() throws -> PolicyEvaluator {
        let large = TableCostTests.Large()
        let compiler = PolicyCompiler(
            registry: TableFixture.registry,
            classes: large.classes,
            suffixes: TableFixture.suffixes
        )
        return try PolicyEvaluator(compiler.compile(large.policy, sessions: large.sessions, history: large.history))
    }

    /// A flow of one of the large policy's 64 sessions, in one of five started inside up to four others, or of an app.
    static func asked(_ random: inout TableRandom) -> Asked {
        func root(_ index: Int) -> SessionRoot {
            SessionRoot(
                process: ProcessKey(pid: Int32(1000 + index), startMicroseconds: 1),
                agent: AgentKey(rawValue: "agent-\(index)"),
                rule: .codeSignature
            )
        }
        let own = random.below(64)
        let around = random.chance(5) ? (1 ... 1 + random.below(4)).map { root((own + $0) % 64) } : []
        let session = try! FlowSession(
            root: root(own),
            kind: .agent,
            chain: SessionChain(sessions: around, leftOut: 0, isComplete: true),
            project: .unknown(.notReported)
        )
        let app = try! AppSignature(team: "EXAMPLETM1", signingIdentifier: "com.example.a")
        let names = (0 ..< random.below(4)).map { _ in
            Fixture.name(name(&random), random.pick([.flow, .dnsAnswer, .tlsClientHello]))
        }
        let address: InternetAddress = random.chance(2)
            ? .ipv4(198, 51, UInt8(random.below(256)), UInt8(random.below(256)))
            : .ipv6(high: 0x2001_0DB8 << 32, low: UInt64(random.below(50000)))
        let destination = FlowDestination(
            names: names,
            remote: random.chance(20)
                ? .unknown(.notReported) : .known(Endpoint(address: address, port: random.pick([443, 443, 22]))),
            direction: .known(.outbound)
        )
        return Asked(
            flow: SignalCase.flow(destination, from: random.chance(5) ? .app(signature: app) : .session(session)),
            facts: RandomFlow.facts(&random)
        )
    }

    /// A name the large policy lists, one its knowledge base holds, one its history holds, or one nothing holds.
    private static func name(_ random: inout TableRandom) -> String {
        switch random.below(5) {
        case 0, 1: "site-\(random.below(600)).host-\(random.below(10)).example"
        case 2: "www.d\(random.below(6)).service-\(random.below(300)).example"
        case 3: "cdn.site-\(random.below(20000)).example"
        default: "a.b.c.never-seen-\(random.below(100_000)).example"
        }
    }

    // MARK: Timing

    /// How long flows took, each timed alone, in microseconds, the shortest first.
    struct Times {
        /// The least processor time each flow took in `passes` passes over them all: what deciding it costs.
        let least: [Double]
        /// The processor time of every single decision. A busy Mac adds to it: other programs empty the caches, and
        /// some decisions run on the slower cores.
        let processor: [Double]
        /// The time that passed over every single decision, waits for a core included.
        let passed: [Double]

        static let passes = 5
    }

    static func times(_ evaluator: PolicyEvaluator, _ asked: [Asked], _ time: PolicyTime) -> Times {
        let moment = EvaluationMoment(time: time)
        var least = [Double](repeating: .infinity, count: asked.count)
        var processor: [Double] = []
        var passed: [Double] = []
        processor.reserveCapacity(asked.count * Times.passes)
        passed.reserveCapacity(asked.count * Times.passes)
        var reasons = 0
        for _ in 0 ..< Times.passes {
            for (place, item) in asked.enumerated() {
                let start = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
                let thread = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
                let decision = evaluator.evaluate(item.flow, facts: item.facts, at: moment).decision
                let took = Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - thread) / 1000
                passed.append(Double(clock_gettime_nsec_np(CLOCK_UPTIME_RAW) - start) / 1000)
                processor.append(took)
                least[place] = min(least[place], took)
                // Every decision has a reason, so none of them can be left out as unused.
                reasons += Int(decision.reason.rawValue)
            }
        }
        #expect(reasons > 0)
        return Times(least: least.sorted(), processor: processor.sorted(), passed: passed.sorted())
    }

    static func report(_ name: String, _ times: Times) {
        let kinds = [("least", times.least), ("processor", times.processor), ("passed", times.passed)]
        for (kind, times) in kinds {
            print(name + String(
                format: ", \(kind): median %.2f us, 99th percentile %.2f, slowest %.2f, of %d",
                times[times.count / 2],
                times[times.count * 99 / 100],
                times[times.count - 1],
                times.count
            ))
        }
    }

    @Test func `deciding a flow on the stated large policy`() throws {
        let evaluator = try Self.large()
        var random = TableRandom(seed: 1)
        let asked = (0 ..< 100_000).map { _ in Self.asked(&random) }
        let now = TableFixture.issued.adding(microseconds: 1)
        _ = Self.times(evaluator, Array(asked.prefix(5000)), now)
        let times = Self.times(evaluator, asked, now)
        Self.report("The stated large policy", times)
        let nested = asked.filter { item in
            guard case let .session(session) = item.flow.actor else { return false }
            return session.chain.sessions.count == 4
        }
        Self.report("  in five sessions", Self.times(evaluator, nested, now))
        #expect(times.least[times.least.count * 99 / 100] <= Self.slowdownBound)
    }

    /// Tables with one long part each, for a flow inside no other session and with its address known. They have no
    /// bound to pass, and they are not the longest walks there are: those found so far are in
    /// `deciding a flow under policies near the caps`.
    @Test func `deciding a flow on tables with one long part`() throws {
        let session = DecisionCase.session()
        let elsewhere = Asked(
            flow: SignalCase.flow(Fixture.destination(
                [Fixture.name("a.b.c.never-seen.example"), Fixture.name("claimed.example", .tlsClientHello)],
                address: SignalCase.elsewhere
            ), from: .session(session)),
            facts: SignalCase.quiet
        )
        func report(_ name: String, _ table: DecisionTable) {
            let asked = Array(repeating: elsewhere, count: 2000)
            Self.report(name, Self.times(PolicyEvaluator(table), asked, DecisionCase.now))
        }
        // Rules on addresses: those on one name are only looked at for a flow known by it.
        let rules = (0 ..< TableSection.rules.maximumCount).map { index in
            Rule(
                id: RuleID(rawValue: Fixture.id(0x200000 + index)),
                subject: .everyone,
                destination: ScopeEntry(.address(.ipv6(high: 0x2001_0DB8 << 32, low: UInt64(0x10000 + index)))),
                verdict: .stop
            )
        }
        let compiler = TableFixture.compiler
        try report(
            "4,096 rules for everyone, on addresses",
            compiler.compile(CompileCase.policy(rules: rules), sessions: [session])
        )
        try report("131,000 addresses and 30,000 ports of anywhere in one scope", TableDecodeCostTests.largest())
        try report("131,072 services in 437 scopes, all of one agent's", TableDecodeCostTests.costliest())
    }

    // MARK: Memory

    @Test func `a million decisions leave nothing behind`() throws {
        let evaluator = try Self.large()
        var random = TableRandom(seed: 2)
        let asked = (0 ..< 1024).map { _ in Self.asked(&random) }
        let moment = EvaluationMoment(time: TableFixture.issued)
        func decideAll(_ count: Int) -> Int {
            var strictness = 0
            for number in 0 ..< count {
                let item = asked[number % asked.count]
                strictness += evaluator.evaluate(item.flow, facts: item.facts, at: moment).decision.verdict.rank
            }
            return strictness
        }
        _ = decideAll(1024)
        let before = TableDecodeCostTests.heapInUse()
        let strictness = decideAll(1_000_000)
        let after = TableDecodeCostTests.heapInUse()
        print("A million decisions: \(after.blocks - before.blocks) blocks more (\(strictness))")
        #expect(after.blocks - before.blocks < 64)
    }

    @Test func `what a table's index costs`() throws {
        let tables = try [
            ("the stated large policy", Self.large().table),
            ("the costliest table", TableDecodeCostTests.costliest()),
            ("a table of 4 MiB", TableDecodeCostTests.largest()),
        ]
        for (name, table) in tables {
            var builds: [Double] = []
            for _ in 0 ..< 11 {
                try builds.append(TableDecodeCostTests.milliseconds { _ = TableIndex(table) })
            }
            builds.sort()
            let before = TableDecodeCostTests.heapInUse()
            let index = TableIndex(table)
            let held = TableDecodeCostTests.heapInUse()
            withExtendedLifetime(index) {}
            print("Index of \(name): \(held.bytes - before.bytes) bytes", terminator: "")
            print(String(format: ", median %.2f ms, slowest %.2f", builds[5], builds[10]))
        }
    }
}
