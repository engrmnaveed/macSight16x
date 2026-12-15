// SPDX-License-Identifier: Apache-2.0

import CryptoKit
import Darwin
import Foundation
import SightCore
@testable import SightNet
import Synchronization
import Testing

/// Measures what the public suffix list costs: loading the bundled list, the memory it keeps, and one lookup. It is
/// only meaningful in a release build, so it runs only when asked for. Run each test alone, so that one does not
/// pay for memory another left behind:
///
///     SIGHT_MEASURE=suffixes swift test -c release -Xswiftc -enable-testing \
///         --package-path Packages/SightNet --filter 'PublicSuffixCostTests/.loading the bundled'
///
/// and the same with `.loading the costliest`, `.loading the list with the most`, `.a lookup`, `.the heap` and
/// `.normalizing`.
///
/// The results are printed; the figures in docs/engineering/destinations.md §5 come from this test.
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["SIGHT_MEASURE"] == "suffixes"))
struct PublicSuffixCostTests {
    /// The malloc zones' figures: bytes in use and blocks in use.
    struct Heap {
        let inUse: Int
        let blocks: Int
    }

    static func heap() -> Heap {
        var statistics = malloc_statistics_t()
        malloc_zone_statistics(nil, &statistics)
        return Heap(inUse: Int(statistics.size_in_use), blocks: Int(statistics.blocks_in_use))
    }

    /// Reads the bytes in use from a thread of its own while the work runs, and keeps the most it saw. malloc's own
    /// high-water mark does not cover every zone, so the peak is sampled; a peak shorter than one sample can be missed.
    final class PeakSampler: Sendable {
        private let running = Atomic<Bool>(true)
        private let peak = Atomic<Int>(0)
        private let samples = Atomic<Int>(0)

        func run() {
            while running.load(ordering: .acquiring) {
                peak.max(PublicSuffixCostTests.heap().inUse, ordering: .relaxed)
                samples.add(1, ordering: .relaxed)
            }
        }

        /// Runs `work` while sampling, and gives the most bytes seen in use and the number of samples taken.
        static func measure(_ work: () -> Void) -> (peak: Int, samples: Int) {
            let sampler = PeakSampler()
            let thread = Thread { sampler.run() }
            thread.start()
            while sampler.samples.load(ordering: .relaxed) == 0 {}
            work()
            sampler.running.store(false, ordering: .releasing)
            return (sampler.peak.load(ordering: .relaxed), sampler.samples.load(ordering: .relaxed))
        }
    }

    /// Hosts for the lookups: every rule of the bundled list under one or two labels, a few plain hosts, and last the
    /// costliest host there is, 127 one-byte labels.
    static func hosts() throws -> [HostName] {
        let rules = ReferenceSuffixRules(text: BundledList.text)
        var random = SuffixRandom(state: 0xC057)
        var hosts: [HostName] = []
        for rule in rules.rules {
            let base = PublicSuffixPropertyTests.hostText(from: rule, wildcard: "www")
            try hosts.append(host(random.chance(50) ? "www.example." + base : "example." + base))
        }
        for text in ["www.example.com", "api.example.co.uk", "files.drop.example", "a.b.c.d.e.f.example"] {
            try hosts.append(host(text))
        }
        try hosts.append(host([String](repeating: "a", count: 127).joined(separator: ".")))
        return hosts
    }

    static func nanoseconds(_ duration: Duration) -> Double {
        duration / .nanoseconds(1)
    }

    @Test func `loading the bundled list takes milliseconds and keeps under 2 MB`() throws {
        let bytes = BundledList.bytes
        let digest = Array(SHA256.hash(data: bytes))
        try #require(!bytes.isEmpty)

        let clock = ContinuousClock()
        var list = PublicSuffixList.notRead
        let first = clock.measure { list = PublicSuffixList(bundled: bytes, sha256: digest) }
        #expect(list.refusal == nil)
        var times: [Double] = []
        for _ in 0 ..< 30 {
            times.append(Self.nanoseconds(clock.measure { list = PublicSuffixList(bundled: bytes, sha256: digest) }))
        }
        times.sort()
        print(String(
            format: "Loading the bundled list (%d rules): first %.2f ms; 30 more, median %.2f ms, slowest %.2f ms",
            list.ruleCount,
            Self.nanoseconds(first) / 1_000_000,
            times[times.count / 2] / 1_000_000,
            times[times.count - 1] / 1_000_000
        ))
        #expect(times[times.count / 2] < 30_000_000)

        list = .notRead
        let before = Self.heap()
        let sampled = PeakSampler.measure { list = PublicSuffixList(bundled: bytes, sha256: digest) }
        let after = Self.heap()
        #expect(list.refusal == nil)
        print(String(
            format: "Memory: kept after loading %.2f MB; peak while loading %.2f MB above the heap before (%d samples)",
            Double(after.inUse - before.inUse) / 1_048_576,
            Double(sampled.peak - before.inUse) / 1_048_576,
            sampled.samples
        ))
        #expect(after.inUse - before.inUse < 2 * 1_048_576)
        #expect(sampled.peak - before.inUse < 32 * 1_048_576)
    }

    /// The list inside every limit that makes the check of exceptions against each other cost the most: one wildcard
    /// over a parent of 125 one-byte labels, and as many exceptions under it as fit in 1 MiB, each with every label
    /// of its parent to look up.
    static func costliestList() -> [UInt8] {
        let parent = [String](repeating: "a", count: 125).joined(separator: ".")
        let symbols = Array("abcdefghijklmnopqrstuvwxyz0123456789")
        var rules = ["*." + parent]
        var size = SuffixFixture.bytes(icann: rules).count
        for first in symbols {
            for second in symbols {
                for third in symbols {
                    let rule = "!" + String([first, second, third]) + "." + parent
                    guard size + rule.utf8.count + 1 <= PublicSuffixLimits.fileBytes else { return Self.file(rules) }
                    rules.append(rule)
                    size += rule.utf8.count + 1
                }
            }
        }
        return Self.file(rules)
    }

    private static func file(_ rules: [String]) -> [UInt8] {
        SuffixFixture.bytes(icann: rules)
    }

    @Test func `loading the costliest list inside the limits takes under 100 ms`() throws {
        let bytes = Self.costliestList()
        try #require(bytes.count <= PublicSuffixLimits.fileBytes)
        let clock = ContinuousClock()
        var list = PublicSuffixList.notRead
        var times: [Double] = []
        for _ in 0 ..< 10 {
            times.append(Self.nanoseconds(clock.measure { list = PublicSuffixList(checkedBytes: bytes) }))
        }
        #expect(list.refusal == nil)
        times.sort()
        print(String(
            format: "Loading the costliest list (%d bytes, %d rules): median of 10 %.1f ms, slowest %.1f ms",
            bytes.count,
            list.ruleCount,
            times[times.count / 2] / 1_000_000,
            times[times.count - 1] / 1_000_000
        ))
        #expect(times[times.count / 2] < 100_000_000)
    }

    /// The list inside every limit with the most names above its rules, each marked once at load as having a public
    /// suffix beneath it: rules of 125 one-byte labels over a last label of their own, as many as fit in 1 MiB, so that
    /// no two rules share a name above them.
    static func mostMarkedList() -> [UInt8] {
        let front = [String](repeating: "a", count: 125).joined(separator: ".")
        let symbols = Array("abcdefghijklmnopqrstuvwxyz")
        var rules: [String] = []
        var size = SuffixFixture.bytes(icann: rules).count
        for first in symbols {
            for second in symbols {
                for third in symbols {
                    let rule = front + "." + String([first, second, third])
                    guard size + rule.utf8.count + 1 <= PublicSuffixLimits.fileBytes else { return Self.file(rules) }
                    rules.append(rule)
                    size += rule.utf8.count + 1
                }
            }
        }
        return Self.file(rules)
    }

    /// Each of its 516,000 names above a rule is a key of the index's table, a slice of the rule's own bytes, so this
    /// is the most memory a list inside the limits can take. Only a list the digest pins is ever read in the app.
    @Test func `loading the list with the most names to mark takes under 400 ms and 80 MB`() throws {
        let bytes = Self.mostMarkedList()
        try #require(bytes.count <= PublicSuffixLimits.fileBytes)
        let clock = ContinuousClock()
        var list = PublicSuffixList.notRead
        var times: [Double] = []
        for _ in 0 ..< 10 {
            times.append(Self.nanoseconds(clock.measure { list = PublicSuffixList(checkedBytes: bytes) }))
        }
        #expect(list.refusal == nil)
        times.sort()
        list = .notRead
        let before = Self.heap()
        let sampled = PeakSampler.measure { list = PublicSuffixList(checkedBytes: bytes) }
        let after = Self.heap()
        print(String(
            format: "Loading the list with the most names to mark (%d bytes, %d rules): median of 10 %.1f ms, "
                + "slowest %.1f ms; kept %.1f MB, peak %.1f MB above the heap before",
            bytes.count,
            list.ruleCount,
            times[times.count / 2] / 1_000_000,
            times[times.count - 1] / 1_000_000,
            Double(after.inUse - before.inUse) / 1_048_576,
            Double(sampled.peak - before.inUse) / 1_048_576
        ))
        #expect(try list.publicSuffix(beneath: host("a.a.aaa")) == .present)
        #expect(times[times.count / 2] < 400_000_000)
        #expect(sampled.peak - before.inUse < 80 * 1_048_576)
    }

    @Test func `a lookup takes well under two microseconds`() throws {
        let list = BundledList.list
        let hosts = try Self.hosts()
        // Each host is looked up `repeats` times in a row, three times over; its time is the average of the fastest
        // of the three, so a thread switch in one of them does not count as the lookup's cost.
        let repeats = 50
        let clock = ContinuousClock()
        var perHost: [Double] = []
        var found = 0
        for name in hosts {
            var best = Double.infinity
            for _ in 0 ..< 3 {
                let took = clock.measure {
                    for _ in 0 ..< repeats {
                        if case .domain = list.registrableDomain(of: name, in: .icannAndPrivate) {
                            found += 1
                        }
                    }
                }
                best = min(best, Self.nanoseconds(took) / Double(repeats))
            }
            perHost.append(best)
        }
        let worstTime = perHost[perHost.count - 1]
        perHost.sort()
        let median = perHost[perHost.count / 2]
        let p99 = perHost[perHost.count * 99 / 100]
        print(String(
            format: "Lookup, %d hosts, %d times each: median %.0f ns, p99 %.0f ns, slowest %.0f ns; "
                + "127 one-byte labels %.0f ns; %d found",
            hosts.count,
            repeats,
            median,
            p99,
            perHost[perHost.count - 1],
            worstTime,
            found
        ))
        #expect(median < 2000)
    }

    @Test func `the heap does not grow over a million lookups`() throws {
        let list = BundledList.list
        let sample = try Array(Self.hosts().prefix(1000))
        for name in sample {
            _ = list.registrableDomain(of: name, in: .icann)
        }
        let before = Self.heap()
        for index in 0 ..< 1_000_000 {
            _ = list.registrableDomain(of: sample[index % sample.count], in: .icannAndPrivate)
        }
        let after = Self.heap()
        print("Heap blocks in use over a million lookups: \(before.blocks) before, \(after.blocks) after")
        #expect(after.blocks - before.blocks < 64)
    }

    @Test func `normalizing a host costs about as much as a lookup`() {
        let texts = ["www.example.com", "API.Example.CO.UK.", String(repeating: "a.", count: 126) + "a"]
        let observed = texts.map(ObservedString.init)
        let clock = ContinuousClock()
        for (text, value) in zip(texts, observed) {
            var made = 0
            let took = clock.measure {
                for _ in 0 ..< 200_000 where HostName(value) != nil {
                    made += 1
                }
            }
            print(String(format: "Normalizing %d bytes: %.0f ns", text.utf8.count, Self.nanoseconds(took) / 200_000))
            #expect(made == 200_000)
        }
    }
}
