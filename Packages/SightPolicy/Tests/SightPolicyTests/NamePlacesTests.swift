// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightPolicy
import Testing

/// Finding a name and the domains above it in a table's pool, against a plain reading that compares every string.
@Suite("Name places")
struct NamePlacesTests {
    static func pool(_ names: [String], others: [TableString] = []) -> TablePool {
        let strings = Set(names.map { TableString(name: TableFixture.observed($0)) } + others)
        return TablePool(strings.sorted { $0.precedes($1) })
    }

    /// What was found, as names.
    static func found(_ name: String, in pool: TablePool) -> (domains: [String], isWhole: Bool) {
        let places = pool.places(of: TableFixture.observed(name))
        let domains = places.domains.map {
            String(bytes: TableString.reversedLabels(pool.bytes(Int($0))), encoding: .ascii) ?? ""
        }
        #expect(places.name == nil || places.name == places.domains.last)
        return (domains, places.name != nil)
    }

    /// The names of the pool that `name` is or is under, by comparing text.
    static func plain(_ name: String, in names: Set<String>) -> [String] {
        names.filter { name == $0 || name.hasSuffix("." + $0) }.sorted { $0.count < $1.count }
    }

    @Test func `a name is found with every domain above it, the shortest first`() {
        let pool = Self.pool(["example", "code.example", "api.code.example", "x.api.code.example", "other.example"])
        let found = Self.found("api.code.example", in: pool)
        #expect(found.domains == ["example", "code.example", "api.code.example"])
        #expect(found.isWhole)
        let under = Self.found("v2.api.code.example", in: pool)
        #expect(under.domains == ["example", "code.example", "api.code.example"])
        #expect(!under.isWhole)
    }

    @Test func `a name that only starts or ends the same is not found`() {
        // Bytes below and above the dot, so that a neighbor sorts on either side of the names under a domain.
        let pool = Self.pool(["code.example", "code-x.example", "codes.example", "code1.example", "a.code-x.example"])
        #expect(Self.found("evilcode.example", in: pool).domains == [])
        #expect(Self.found("cod.example", in: pool).domains == [])
        #expect(Self.found("a.code.example", in: pool).domains == ["code.example"])
        #expect(Self.found("a.codes.example", in: pool).domains == ["codes.example"])
        #expect(Self.found("a.code-x.example", in: pool).domains == ["code-x.example", "a.code-x.example"])
        #expect(Self.found("code.example.evil", in: pool).domains == [])
    }

    @Test func `keys that read as a name are not names`() {
        let key = TableString(kind: .serviceKey, text: "example")
        let pool = Self.pool(["code.example"], others: [key])
        #expect(pool.nameCount == 1)
        #expect(Self.found("example", in: pool).domains == [])
        #expect(pool.place(of: .serviceKey, "example") == 1)
        #expect(pool.place(of: .agentKey, "example") == nil)
        #expect(pool.place(of: .serviceKey, "exampl") == nil)
        #expect(TablePool().nameCount == 0)
        #expect(TablePool().places(of: TableFixture.observed("example")) == NamePlaces())
    }

    /// A pool that holds longer names than any list can, as no compiled table does. Only the domains of up to 16 labels
    /// are found, and a longer name is never found itself.
    @Test func `a name is found with the domains above it that have up to 16 labels`() {
        let labels = [String](repeating: "a", count: 126)
        let names = (0 ... 126).map { (labels.prefix($0) + ["b"]).joined(separator: ".") }
        let pool = Self.pool(names)
        for count in 1 ... 127 {
            let found = Self.found(names[count - 1], in: pool)
            #expect(found.domains == Array(names.prefix(min(count, 16))), "\(count) labels")
            #expect(found.isWhole == (count <= 16), "\(count) labels")
        }
    }

    @Test func `every name is found as comparing text finds it`() {
        let labels = ["a", "a-", "a0", "aa", "ab", "b", "b-a", "z"]
        for seed in FuzzRun(defaultCount: 300).seeds {
            var random = TableRandom(seed: seed)
            func draw() -> String {
                (0 ..< 1 + random.below(5)).map { _ in random.pick(labels) }.joined(separator: ".")
            }
            // A label may not end in a hyphen in some forms, so only text that is a name is used.
            let names = Set((0 ..< random.below(40)).map { _ in draw() }
                .filter { HostName(ObservedString($0)) != nil })
            let pool = Self.pool(Array(names), others: [TableString(kind: .agentKey, text: "a")])
            for _ in 0 ..< 20 {
                let name = random.chance(3) ? names.min() ?? "a" : draw()
                guard HostName(ObservedString(name)) != nil else { continue }
                let found = Self.found(name, in: pool)
                #expect(found.domains == Self.plain(name, in: names), "seed \(seed): \(name)")
                #expect(found.isWhole == names.contains(name), "seed \(seed): \(name)")
            }
        }
    }
}
