// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightNet
import Testing

/// The limit on what a file's strings cost the decision table's string pool (destinations.md §6.1; M3-22 part a): a
/// file at the limit is read, one byte more is refused, and the check comes where the reader's other counts do.
@Suite("Knowledge base: the cost to the table's pool")
struct DestinationTablePoolTests {
    /// A domain of exactly `length` bytes made of `unique` and filler labels of `b`: valid, with nothing beneath it.
    static func name(_ unique: String, length: Int) -> String {
        let remaining = length - unique.utf8.count - 1
        precondition(remaining >= 1 && length <= HostName.maximumBytes, "a name of this length")
        let labels = (remaining + 1 + 63) / 64
        let characters = remaining - (labels - 1)
        let parts = (0 ..< labels).map { String(
            repeating: "b",
            count: characters / labels + ($0 < characters % labels ? 1 : 0)
        ) }
        return ([unique] + parts).joined(separator: ".")
    }

    /// `services` services in `categories` of the fixture's categories, each with `own` domains and `shared` shared
    /// domains, whose lengths together make the file cost exactly `cost` bytes to the pool plus `extra`.
    static func file(services count: Int, own: Int, shared: Int, cost: Int, extra: Int = 0) -> FixtureJSON {
        let categories = ["code-hosting", "analytics"]
        let keys = (0 ..< count).map { "service-\($0)" }
        let perString = DestinationLimits.poolBytesPerString
        let keyCost = keys.reduce(0) { $0 + $1.utf8.count + perString }
        let categoryCost = categories.prefix(min(count, categories.count)).reduce(0) { $0 + $1.utf8.count + perString }
        let domains = count * (own + shared)
        let budget = cost + extra - keyCost - categoryCost - domains * perString
        var lengths = [Int](repeating: budget / domains, count: domains)
        for place in 0 ..< budget % domains {
            lengths[place] += 1
        }
        var next = 0
        var services: [FixtureJSON] = []
        for (place, key) in keys.enumerated() {
            func take(_ prefix: String, _ number: Int) -> FixtureJSON {
                defer { next += 1 }
                return .string(name("\(prefix)\(place)x\(number)", length: lengths[next]))
            }
            services.append(KnowledgeFile.service(
                key: .string(key),
                category: .string(categories[place % min(count, categories.count)]),
                domains: .array((0 ..< own).map { take("d", $0) }),
                sharedDomains: .array((0 ..< shared).map { take("s", $0) })
            ))
        }
        return KnowledgeFile.file(services: .array(services))
    }

    @Test func `the limit is 704 KiB and each string costs its bytes and two`() {
        #expect(DestinationLimits.tablePoolBytes == 704 * 1024)
        #expect(DestinationLimits.poolBytesPerString == 2)
    }

    @Test(arguments: [
        ("many long names, few services", 100, 24, 8),
        ("many services of few names", 700, 4, 2),
        ("one category's worth of services", 130, 32, 0),
    ])
    func `a file that costs exactly the limit is read, and one byte more is refused`(
        _: String,
        services: Int,
        own: Int,
        shared: Int
    ) throws {
        let atLimit = Self.file(services: services, own: own, shared: shared, cost: DestinationLimits.tablePoolBytes)
        let past = Self.file(
            services: services,
            own: own,
            shared: shared,
            cost: DestinationLimits.tablePoolBytes,
            extra: 1
        )
        #expect(atLimit.bytes.count <= DestinationLimits.fileBytes && past.bytes.count <= DestinationLimits.fileBytes)
        let knowledge = try KnowledgeFile.read(atLimit)
        #expect(knowledge.tablePoolBytes == DestinationLimits.tablePoolBytes)
        #expect(knowledge.services.count == services)
        #expect(KnowledgeFile.refusal(past) == .tooCostlyForTable)
    }

    @Test func `the cost of a file is the sum of its keys, its categories once and its domains, each with two more`(
    ) throws {
        let file = KnowledgeFile.file(services: [
            KnowledgeFile.service(
                key: "ab",
                domains: ["code.example", "docs.example"],
                sharedDomains: ["pages.example"]
            ),
            KnowledgeFile.service(key: "cde", category: "code-hosting", domains: ["x.example"]),
            KnowledgeFile.service(key: "f", category: "analytics", domains: ["y.example"]),
        ])
        let knowledge = try KnowledgeFile.read(file)
        let keys = (2 + 2) + (3 + 2) + (1 + 2)
        let categories = ("code-hosting".utf8.count + 2) + ("analytics".utf8.count + 2)
        let domains = [12, 12, 13, 9, 9].reduce(0) { $0 + $1 + 2 }
        #expect(knowledge.tablePoolBytes == keys + categories + domains)
        #expect(DestinationKnowledgeBase.listingNothing(suffixes: FixtureSuffixes.list).tablePoolBytes == 0)
    }

    // MARK: Where the check comes

    @Test func `the file's own counts are checked before the cost of the strings they size`() {
        // Services that use the whole pool but one domain, then a service with 33 domains: its count is refused as
        // the count it is, before any of its 33 domains is read or counted.
        let nearly = Self.file(services: 100, own: 24, shared: 8, cost: DestinationLimits.tablePoolBytes - 100)
        guard case var .object(members) = nearly,
              let place = members.firstIndex(where: { $0.0 == "services" }),
              case var .array(services) = members[place].1
        else {
            Issue.record("the file is an object with services")
            return
        }
        services.append(KnowledgeFile.service(
            key: "last-one",
            domains: .array((0 ..< 33).map { .string(Self.name("z\($0)", length: 100)) })
        ))
        members[place] = ("services", .array(services))
        #expect(KnowledgeFile.refusal(.object(members)) == .badDomainCount)
    }

    @Test func `the cost is refused where it is reached, before a later fault of the file is read`() {
        let past = Self.file(services: 100, own: 24, shared: 8, cost: DestinationLimits.tablePoolBytes, extra: 1)
        guard case var .object(members) = past,
              let place = members.firstIndex(where: { $0.0 == "services" }),
              case var .array(services) = members[place].1
        else {
            Issue.record("the file is an object with services")
            return
        }
        // After the last service: one with a bad key, which the reader would refuse if it got there; and the same
        // domain twice, which the index would refuse once the services were read.
        services.append(KnowledgeFile.service(key: "Bad Key"))
        members[place] = ("services", .array(services))
        #expect(KnowledgeFile.refusal(.object(members)) == .tooCostlyForTable)

        let repeated = Self.file(services: 100, own: 24, shared: 8, cost: DestinationLimits.tablePoolBytes, extra: 1)
        guard case var .object(more) = repeated,
              let spot = more.firstIndex(where: { $0.0 == "services" }),
              case var .array(list) = more[spot].1
        else {
            Issue.record("the file is an object with services")
            return
        }
        list.append(KnowledgeFile.service(key: "other-one", domains: ["code.example"]))
        list.append(KnowledgeFile.service(key: "another-one", domains: ["code.example"]))
        more[spot] = ("services", .array(list))
        #expect(KnowledgeFile.refusal(.object(more)) == .tooCostlyForTable)
    }

    @Test func `a file a thousand bytes inside the limit is read`() {
        let near = Self.file(services: 100, own: 24, shared: 8, cost: DestinationLimits.tablePoolBytes - 1000)
        #expect(KnowledgeFile.refusal(near) == nil)
    }

    /// The file with `more` services after its own.
    static func appending(_ more: [FixtureJSON], to file: FixtureJSON) -> FixtureJSON? {
        guard case var .object(members) = file,
              let place = members.firstIndex(where: { $0.0 == "services" }),
              case var .array(services) = members[place].1
        else { return nil }
        services += more
        members[place] = ("services", .array(services))
        return .object(members)
    }

    @Test func `a key and a category are counted before the service's own domain count is judged`() throws {
        // 5 bytes inside the limit, then a service with a key of 10 bytes (12 for the pool) and 33 domains: the key
        // takes the file past the limit, and that is refused before the 33 domains are looked at.
        let base = Self.file(services: 100, own: 24, shared: 8, cost: DestinationLimits.tablePoolBytes - 5)
        let service = KnowledgeFile.service(
            key: "abcdefghij",
            domains: .array((0 ..< 33).map { .string(Self.name("z\($0)", length: 40)) })
        )
        let file = try #require(Self.appending([service], to: base))
        #expect(KnowledgeFile.refusal(file) == .tooCostlyForTable)
        // With room for the key, the same service is refused for its 33 domains.
        let roomy = try #require(Self.appending(
            [service],
            to: Self.file(services: 100, own: 24, shared: 8, cost: DestinationLimits.tablePoolBytes - 100)
        ))
        #expect(KnowledgeFile.refusal(roomy) == .badDomainCount)
    }

    @Test func `a domain is counted after its own rules, so a public suffix is refused as one at the limit`() throws {
        // The file, the next service's key and its first domain (`good.example`, 12 bytes, 14 for the pool) leave 1
        // byte; its second domain, `co.example`, a public suffix of the fixture list, would cost 12 and pass the limit.
        // It is refused for what it is, since a domain's rules come before its cost is counted.
        let base = Self.file(services: 100, own: 24, shared: 8, cost: DestinationLimits.tablePoolBytes - 1 - 5 - 14)
        let service = KnowledgeFile.service(
            key: "abc",
            category: "code-hosting",
            domains: ["good.example", "co.example"]
        )
        let file = try #require(Self.appending([service], to: base))
        #expect(KnowledgeFile.refusal(file) == .publicSuffix)
        // The same service with an ordinary second domain is over the limit, by that domain.
        let ordinary = KnowledgeFile.service(
            key: "abc",
            category: "code-hosting",
            domains: ["good.example", "other.example"]
        )
        #expect(KnowledgeFile.refusal(try #require(Self.appending([ordinary], to: base))) == .tooCostlyForTable)
    }
}
