// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightNet
import Testing

/// Measures what the knowledge base costs: loading the largest file, the memory it keeps, and a lookup, which is on
/// the path of every connection the app shows. It is only meaningful in a release build, so it runs only when asked
/// for. Run each test alone, so that one does not pay for memory another left behind:
///
///     SIGHT_MEASURE=destinations swift test -c release -Xswiftc -enable-testing \
///         --package-path Packages/SightNet --filter 'DestinationCostTests/.loading the largest'
///
/// and the same with `.loading files`, `.a lookup`, `.working out`, `.the heap` and `.the costliest`.
///
/// The results are printed; the figures in docs/engineering/destinations.md §5 come from this test.
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["SIGHT_MEASURE"] == "destinations"))
struct DestinationCostTests {
    static let serviceCount = DestinationLimits.services
    static let domainsPerService = 8

    /// The plan's large file: 2,048 services of 8 domains each, the most domains a file may list, with descriptions
    /// long enough to bring it close to 1 MiB.
    static let largeFile: [UInt8] = {
        // Each byte more in every description adds one byte a service.
        let shortest = file(descriptionBytes: 1).count
        let room = (DestinationLimits.fileBytes - shortest) / serviceCount
        return file(descriptionBytes: min(DestinationLimits.descriptionBytes, 1 + room))
    }()

    static func file(descriptionBytes: Int) -> [UInt8] {
        let description = String(repeating: "d", count: descriptionBytes)
        let services = (0 ..< serviceCount).map { place in
            KnowledgeFile.service(
                key: .string("service-\(place)"),
                description: .string(description),
                domains: .array((0 ..< domainsPerService).map { .string("d\($0).s\(place).code.example") }),
                sources: [.string("https://s\(place).code.example/docs/network")]
            )
        }
        return KnowledgeFile.file(services: .array(services)).bytes
    }

    static let knowledge: DestinationKnowledgeBase = (try? DestinationKnowledgeBase(
        decoding: largeFile,
        suffixes: BundledList.list
    ))
        ?? .listingNothing(suffixes: .notRead)

    /// Hosts under the large file's domains, one to four labels deep, in a seeded order.
    static func recognizedHosts(_ count: Int) throws -> [HostName] {
        var random = KnowledgeRandom(state: 0xD057)
        return try (0 ..< count).map { _ in
            var text = "d\(random.below(domainsPerService)).s\(random.below(serviceCount)).code.example"
            for _ in 0 ..< random.below(4) {
                text = random.pick(["www", "api", "eu", "cdn", "a1"]) + "." + text
            }
            return try host(text)
        }
    }

    /// Hosts no service names: under other names, beside the large file's domains, and under real endings of the
    /// bundled list.
    static func unrecognizedHosts(_ count: Int) throws -> [HostName] {
        var random = KnowledgeRandom(state: 0x0DD5)
        let endings = ["com", "co.uk", "github.io", "example", "s3.amazonaws.com", "test", "kawasaki.jp"]
        return try (0 ..< count).map { _ in
            var text = "n\(random.below(100_000))." + random.pick(endings)
            for _ in 0 ..< random.below(3) {
                text = random.pick(["www", "api", "eu", "cdn", "a1"]) + "." + text
            }
            return try host(text)
        }
    }

    static func nanoseconds(_ duration: Duration) -> Double {
        duration / .nanoseconds(1)
    }

    /// Each host looked up `repeats` times in a row, three times over; its time is the average of the fastest of the
    /// three, so a thread switch in one does not count as the lookup's cost. Sorted.
    static func perHost(_ hosts: [HostName], _ knowledge: DestinationKnowledgeBase) -> [Double] {
        let repeats = 50
        let clock = ContinuousClock()
        var times: [Double] = []
        var named = 0
        for name in hosts {
            var best = Double.infinity
            for _ in 0 ..< 3 {
                let took = clock.measure {
                    for _ in 0 ..< repeats {
                        if case .service = knowledge.lookUp(name) {
                            named += 1
                        }
                    }
                }
                best = min(best, nanoseconds(took) / Double(repeats))
            }
            times.append(best)
        }
        #expect(named >= 0)
        return times.sorted()
    }

    @Test func `loading the largest file takes milliseconds and keeps under 2 MB`() throws {
        let bytes = Self.largeFile
        let list = BundledList.list
        try #require(list.refusal == nil)
        #expect(bytes.count <= DestinationLimits.fileBytes)
        let clock = ContinuousClock()
        var knowledge = DestinationKnowledgeBase.listingNothing(suffixes: list)
        let first = clock.measure { knowledge = Self.load(bytes, list) }
        #expect(knowledge.services.count == Self.serviceCount)
        var times: [Double] = []
        for _ in 0 ..< 10 {
            times.append(Self.nanoseconds(clock.measure { knowledge = Self.load(bytes, list) }))
        }
        times.sort()
        print(String(
            format: "Loading a knowledge base of %d bytes (%d services, %d domains): first %.1f ms; "
                + "10 more, median %.1f ms, slowest %.1f ms",
            bytes.count,
            knowledge.services.count,
            knowledge.services.reduce(0) { $0 + $1.domains.count },
            Self.nanoseconds(first) / 1_000_000,
            times[times.count / 2] / 1_000_000,
            times[times.count - 1] / 1_000_000
        ))
        #expect(times[times.count / 2] < 30_000_000)

        knowledge = .listingNothing(suffixes: list)
        let before = PublicSuffixCostTests.heap()
        let sampled = PublicSuffixCostTests.PeakSampler.measure { knowledge = Self.load(bytes, list) }
        let after = PublicSuffixCostTests.heap()
        #expect(knowledge.services.count == Self.serviceCount)
        print(String(
            format: "Memory: kept after loading %.2f MB; peak while loading %.2f MB above the heap before (%d samples)",
            Double(after.inUse - before.inUse) / 1_048_576,
            Double(sampled.peak - before.inUse) / 1_048_576,
            sampled.samples
        ))
        #expect(sampled.peak - before.inUse < 32 * 1_048_576)

        // The index alone, built again from the services already read.
        let services = knowledge.services
        var index = DestinationIndex()
        let beforeIndex = PublicSuffixCostTests.heap()
        index = try DestinationIndex(services, everyMatchShared: false)
        let afterIndex = PublicSuffixCostTests.heap()
        print(String(
            format: "Memory kept by the index of %d domains: %.2f MB",
            services.reduce(0) { $0 + $1.domains.count },
            Double(afterIndex.inUse - beforeIndex.inUse) / 1_048_576
        ))
        #expect(try index.longestMatch(host("d0.s0.code.example")) != nil)
        #expect(afterIndex.inUse - beforeIndex.inUse < 2 * 1_048_576)
    }

    static func load(_ bytes: [UInt8], _ list: PublicSuffixList) -> DestinationKnowledgeBase {
        (try? DestinationKnowledgeBase(decoding: bytes, suffixes: list)) ?? .listingNothing(suffixes: .notRead)
    }

    @Test func `a lookup takes about a microsecond, recognized or not`() throws {
        let knowledge = Self.knowledge
        try #require(knowledge.services.count == Self.serviceCount)
        let recognized = try Self.perHost(Self.recognizedHosts(4000), knowledge)
        let unrecognized = try Self.perHost(Self.unrecognizedHosts(4000), knowledge)
        for (name, times) in [("recognized", recognized), ("not recognized", unrecognized)] {
            print(String(
                format: "Lookup of a host %@, 4,000 hosts, 50 times each: median %.0f ns, p99 %.0f ns, slowest %.0f ns",
                name,
                times[times.count / 2],
                times[times.count * 99 / 100],
                times[times.count - 1]
            ))
        }
        #expect(recognized[recognized.count / 2] < 1000)
        #expect(recognized[recognized.count * 99 / 100] < 5000)
        #expect(unrecognized[unrecognized.count / 2] < 2000)
    }

    @Test func `working out 100,000 stored hosts again takes well under half a second`() throws {
        let knowledge = Self.knowledge
        let hosts = try Self.recognizedHosts(50000) + Self.unrecognizedHosts(50000)
        let clock = ContinuousClock()
        var named = 0
        var times: [Double] = []
        for _ in 0 ..< 5 {
            named = 0
            times.append(Self.nanoseconds(clock.measure {
                for name in hosts {
                    if case .service = knowledge.lookUp(name) {
                        named += 1
                    }
                }
            }))
        }
        times.sort()
        print(String(
            format: "100,000 hosts looked up (%d named): median of 5 %.1f ms, slowest %.1f ms",
            named,
            times[2] / 1_000_000,
            times[4] / 1_000_000
        ))
        #expect(named == 50000)
        #expect(times[2] < 500_000_000)
    }

    @Test func `the heap does not grow over a million lookups`() throws {
        let knowledge = Self.knowledge
        let sample = try Self.recognizedHosts(500) + Self.unrecognizedHosts(500)
        for name in sample {
            _ = knowledge.lookUp(name)
        }
        let before = PublicSuffixCostTests.heap()
        for index in 0 ..< 1_000_000 {
            _ = knowledge.lookUp(sample[index % sample.count])
        }
        let after = PublicSuffixCostTests.heap()
        print("Heap blocks in use over a million lookups: \(before.blocks) before, \(after.blocks) after")
        #expect(after.blocks - before.blocks < 64)
    }

    @Test func `the costliest host is looked up in microseconds, and a longer one is no name`() throws {
        let knowledge = Self.knowledge
        let costliest = try host([String](repeating: "a", count: 127).joined(separator: "."))
        let underDomain = try host([String](repeating: "a", count: 118).joined(separator: ".") + ".s0.code.example")
        let clock = ContinuousClock()
        for (name, value) in [("127 one-byte labels", costliest), ("121 labels, under a domain", underDomain)] {
            var best = Double.infinity
            for _ in 0 ..< 5 {
                best = min(best, Self.nanoseconds(clock.measure {
                    for _ in 0 ..< 100 {
                        _ = knowledge.lookUp(value)
                    }
                }) / 100)
            }
            print(String(format: "The costliest host, %@: %.0f ns", name, best))
            #expect(best < 50000)
        }
        let fourKiB = ObservedString(String(repeating: "a.", count: 2047) + "a")
        #expect(knowledge.lookUp(fourKiB) == .notAHostName)
    }
}

/// Files that cost more to load than the plan's large file.
extension DestinationCostTests {
    /// The largest file `make` gives that fits in 1 MiB, trying sizes from `largest` down.
    static func largestFitting(from largest: Int, _ make: (Int) -> [UInt8]) -> [UInt8] {
        for size in stride(from: largest, to: 0, by: -1) {
            let bytes = make(size)
            if bytes.count <= DestinationLimits.fileBytes {
                return bytes
            }
        }
        return []
    }

    /// What a file may cost the decision table's pool, with 64 bytes left for the one category these files name.
    static let poolBytes = DestinationLimits.tablePoolBytes - 64

    /// Two shapes the review of 11 December 2026 found costlier: every name, owner and description made of combining
    /// marks after one letter, and as many domains of the most labels as fit, which the file's cost to the decision
    /// table's pool bounds: 33 bytes for each domain and up to 13 for each key.
    static let costlyShapes: [(String, [UInt8])] = [
        ("2,048 services of 8 domains, texts of combining marks", largestFitting(from: 79) { marks in
            let services = (0 ..< serviceCount).map { place in
                KnowledgeFile.service(
                    key: .string("service-\(place)"),
                    name: .string("a" + String(repeating: "\u{301}\u{300}", count: 13) + "\(place)"),
                    owner: .string("o" + String(repeating: "\u{301}", count: 30)),
                    description: .string("d" + String(repeating: "\u{301}", count: marks)),
                    domains: .array((0 ..< domainsPerService).map { .string("d\($0).s\(place).code.example") }),
                    sources: [.string("https://code.example/docs/\(place)")]
                )
            }
            return KnowledgeFile.file(services: .array(services)).bytes
        }),
        ("services of 32 domains of 16 labels", largestFitting(from: poolBytes / (32 * 33 + 13)) { count in
            let services = (0 ..< count).map { place in
                KnowledgeFile.service(
                    key: .string("service-\(place)"),
                    name: .string("S\(place)"),
                    owner: "O",
                    description: "D",
                    domains: .array((0 ..< 32).map { slot in
                        // The domain's number, one digit a label, then one-byte labels up to 16.
                        let digits = String(place * 32 + slot).map { "\($0)." }
                        let more = HostName.maximumListedLabels - digits.count - 1
                        return .string(digits.joined() + String(repeating: "a.", count: more) + "x")
                    }),
                    sources: [.string("https://code.example/docs/\(place)")]
                )
            }
            return KnowledgeFile.file(services: .array(services)).bytes
        }),
    ]

    @Test func `loading files of the costliest shapes misses the 30 ms target, by how much`() {
        let list = BundledList.list
        let clock = ContinuousClock()
        for (name, bytes) in Self.costlyShapes {
            var knowledge = DestinationKnowledgeBase.listingNothing(suffixes: list)
            var times: [Double] = []
            for _ in 0 ..< 10 {
                times.append(Self.nanoseconds(clock.measure { knowledge = Self.load(bytes, list) }))
            }
            times.sort()
            knowledge = .listingNothing(suffixes: list)
            let before = PublicSuffixCostTests.heap()
            let sampled = PublicSuffixCostTests.PeakSampler.measure { knowledge = Self.load(bytes, list) }
            print(String(
                format: "Loading %@ (%d bytes, %d domains): median of 10 %.1f ms, slowest %.1f ms; peak %.1f MB",
                name,
                bytes.count,
                knowledge.services.reduce(0) { $0 + $1.domains.count },
                times[times.count / 2] / 1_000_000,
                times[times.count - 1] / 1_000_000,
                Double(sampled.peak - before.inUse) / 1_048_576
            ))
            #expect(!knowledge.services.isEmpty, "\(name) was refused")
            #expect(times[times.count / 2] < 250_000_000)
        }
    }
}
