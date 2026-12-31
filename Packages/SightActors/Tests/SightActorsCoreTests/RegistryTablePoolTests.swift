// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightActorsCore
import SightCore
import Testing

/// Registry files made to cost the decision table's string pool an exact number of bytes (M3-22). Every key starts
/// with its own prefix and every host with a label of its own, so nothing in one file repeats unless a test says so.
enum RegistryPoolFile {
    /// One entry, as far as the pool is concerned. Its name, vendor and rule are made from its place in the file.
    struct Entry {
        var key: String
        var kind = "agent"
        var hosts: [String] = []
    }

    /// The most a filler entry can cost: a key of 64 bytes and 16 hosts of 253 bytes.
    static let mostPerEntry = (RegistryLimits.keyBytes + 2) + RegistryLimits.modelHosts * (HostName.maximumBytes + 2)

    /// A host name of exactly `length` bytes: `unique`, then filler labels of `b`, none longer than 63 bytes.
    static func host(_ unique: String, length: Int) -> String {
        let remaining = length - unique.utf8.count - 1
        precondition(remaining >= 1 && length <= HostName.maximumBytes, "a host of this length")
        let labels = (remaining + 1 + 63) / 64
        let characters = remaining - (labels - 1)
        let parts = (0 ..< labels).map {
            String(repeating: "b", count: characters / labels + ($0 < characters % labels ? 1 : 0))
        }
        return ([unique] + parts).joined(separator: ".")
    }

    /// A key of exactly `length` bytes that starts with `prefix`.
    static func key(_ prefix: String, length: Int) -> String {
        precondition(length >= prefix.utf8.count && length <= RegistryLimits.keyBytes, "a key of this length")
        return prefix + String(repeating: "a", count: length - prefix.utf8.count)
    }

    /// The cost of `entries` by the rule, written out a third time, apart from the reader and from
    /// `AgentRegistry.tablePoolBytes`: each agent's and bot's key, and each host once, with two bytes more.
    static func cost(_ entries: [Entry]) -> Int {
        let keys = entries.filter { $0.kind != "app" }.reduce(0) { $0 + $1.key.utf8.count + 2 }
        let hosts = Set(entries.flatMap(\.hosts)).reduce(0) { $0 + $1.utf8.count + 2 }
        return keys + hosts
    }

    /// Agents that cost exactly `cost` bytes, `cost` 0 or at least 6, each with as long a key and as many and as long
    /// hosts as it may have: the fewest entries, with the longest strings. `tag` keeps their keys and hosts apart from
    /// those of other fillers in one file.
    static func agents(costing cost: Int, tag: String = "zf") -> [Entry] {
        var left = cost
        var values: [Int] = []
        while left > mostPerEntry {
            let value = min(mostPerEntry, left - 6)
            values.append(value)
            left -= value
        }
        if left > 0 {
            precondition(left >= 6, "a cost an agent can have")
            values.append(left)
        }
        return values.enumerated().map { place, value in
            let prefix = "\(tag)\(place)"
            if value <= RegistryLimits.keyBytes + 2 {
                return Entry(key: key(prefix, length: value - 2))
            }
            let keyCost = max(6, value - RegistryLimits.modelHosts * (HostName.maximumBytes + 2))
            return Entry(key: key(prefix, length: keyCost - 2), hosts: hosts(prefix, costing: value - keyCost))
        }
    }

    /// Apps whose hosts cost exactly `cost` bytes, `cost` 0 or at least 64. Their keys cost nothing.
    static func apps(costing cost: Int, tag: String = "za") -> [Entry] {
        let most = RegistryLimits.modelHosts * (HostName.maximumBytes + 2)
        var left = cost
        var values: [Int] = []
        while left > most {
            let value = min(most, left - 64)
            values.append(value)
            left -= value
        }
        if left > 0 {
            precondition(left >= 64, "a cost an app's hosts can have")
            values.append(left)
        }
        return values.enumerated().map { place, value in
            let prefix = "\(tag)\(place)"
            return Entry(key: key(prefix, length: 40), kind: "app", hosts: hosts(prefix, costing: value))
        }
    }

    /// Hosts that cost exactly `cost` bytes, at least 61 and at most 16 hosts' worth, as evenly as they can.
    static func hosts(_ prefix: String, costing cost: Int) -> [String] {
        let count = (cost + HostName.maximumBytes + 1) / (HostName.maximumBytes + 2)
        return (0 ..< count).map { place in
            let share = cost / count + (place < cost % count ? 1 : 0)
            return host("\(prefix)x\(place)", length: share - 2)
        }
    }

    /// The file of these entries, in this order, each with a signature rule of its own.
    static func file(_ entries: [Entry]) -> JSONValue {
        File.file(agents: .array(entries.enumerated().map { place, entry in
            File.entry(
                key: .string(entry.key),
                name: .string("Pool Entry \(place)"),
                kind: .string(entry.kind),
                sessionRoot: .bool(entry.kind != "app"),
                match: [File.signature(id: .string("com.example.pool\(place)"))],
                modelHosts: .array(entry.hosts.map { .string($0) })
            )
        }))
    }
}

/// The limit on what a registry file's strings cost the decision table's string pool (actors-and-agents §3; M3-22):
/// the strings the policy compiler can take from a registry, each once, as its bytes and two more. A file at the limit
/// is read, one byte more is refused, and the check comes where the reader's other checks do.
@Suite("Registry: the cost to the table's pool")
struct RegistryTablePoolTests {
    typealias Pool = RegistryPoolFile

    static let limit = RegistryLimits.tablePoolBytes

    @Test func `the limit is 32 KiB and each string costs its bytes and two`() {
        #expect(RegistryLimits.tablePoolBytes == 32 * 1024)
        #expect(RegistryLimits.poolBytesPerString == 2)
        #expect(RegistryRefusal.tooCostlyForTable.kind == .malformed)
    }

    @Test func `the cost is each agent's and bot's key and each model host once, each with two more`() throws {
        let file = File.file(agents: [
            File.entry(key: "ab", modelHosts: ["x.example", "yy.example"]),
            File.entry(
                key: "cde",
                kind: "bot",
                match: [File.signature(id: "com.example.b")],
                modelHosts: ["x.example", "z.example"]
            ),
            // An app's key is never a string the compiler takes from a registry; its hosts are.
            File.entry(
                key: "long-app-key",
                kind: "app",
                sessionRoot: false,
                match: [File.signature(id: "com.example.c")],
                modelHosts: ["w.example", "yy.example"],
                defaultScope: "model-only"
            ),
        ])
        let registry = try File.read(file)
        let keys = (2 + 2) + (3 + 2)
        let hosts = (9 + 2) + (10 + 2) + (9 + 2) + (9 + 2)
        #expect(registry.tablePoolBytes == keys + hosts)
        #expect(AgentRegistry.empty.tablePoolBytes == 0)
    }

    @Test func `the bundled file is read and costs 33 bytes, its three agents' keys`() throws {
        let root = URL(filePath: #filePath)
            .deletingLastPathComponent() // SightActorsCoreTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // SightActors
            .deletingLastPathComponent() // Packages
            .deletingLastPathComponent()
        let bytes = try Array(Data(contentsOf: root.appending(path: "Resources/Registry/agents.json")))
        let registry = try AgentRegistry(decoding: bytes)
        // Only the three keys `claude-code`, `codex` and `copilot-cli` count. No entry lists a model host yet.
        #expect(registry.tablePoolBytes == (11 + 2) + (5 + 2) + (11 + 2))
        #expect(registry.entries.allSatisfy { $0.modelHosts.isEmpty })
        #expect(Self.limit - registry.tablePoolBytes == 32735)
    }

    // MARK: At the limit

    /// Shapes of a registry that reach the limit: entries in the file before the filler that fills it to the byte.
    struct Shape {
        let name: String
        let start: [Pool.Entry]
        let fillWithApps: Bool

        func filler(_ cost: Int) -> [Pool.Entry] {
            fillWithApps ? Pool.apps(costing: cost) : Pool.agents(costing: cost)
        }
    }

    static let sharedHosts = (0 ..< 16).map { Pool.host("s\($0)", length: 200) }

    static let shapes = [
        Shape(name: "the fewest agents, with the longest hosts", start: [], fillWithApps: false),
        Shape(
            name: "the most entries, 250 agents with keys of 64 bytes and agents with long hosts",
            start: (0 ..< 250).map { Pool.Entry(key: Pool.key("k\($0)-", length: 64)) },
            fillWithApps: false
        ),
        Shape(name: "apps' hosts alone", start: [], fillWithApps: true),
        Shape(
            name: "hosts listed by an agent, a bot and an app, counted once",
            start: [
                Pool.Entry(key: "shared-a", hosts: sharedHosts),
                Pool.Entry(key: "shared-b", kind: "bot", hosts: sharedHosts),
                Pool.Entry(key: "shared-c", kind: "app", hosts: sharedHosts),
            ],
            fillWithApps: false
        ),
    ]

    @Test(arguments: shapes.indices)
    func `a file that costs exactly the limit is read, one byte less is read, and one byte more is refused`(
        _ shape: Int
    ) throws {
        let name = Self.shapes[shape].name
        let start = Self.shapes[shape].start
        let room = Self.limit - Pool.cost(start)
        for (change, expected) in [(0, Optional(Self.limit)), (-1, Self.limit - 1), (1, nil)] {
            let entries = start + Self.shapes[shape].filler(room + change)
            #expect(Pool.cost(entries) == Self.limit + change, "\(name)")
            #expect(entries.count <= RegistryLimits.entries, "\(name)")
            let file = Pool.file(entries)
            #expect(file.bytes.count <= RegistryLimits.fileBytes, "\(name)")
            if let expected {
                let registry = try File.read(file)
                #expect(registry.tablePoolBytes == expected, "\(name)")
                #expect(registry.entries.count == entries.count, "\(name)")
            } else {
                #expect(File.refusal(file) == .tooCostlyForTable, "\(name)")
            }
        }
    }

    // MARK: Where the check comes

    /// A file that costs `cost` bytes, then `entry`, whose own rule is the signature `com.example.last`.
    static func file(costing cost: Int, then entry: JSONValue) -> JSONValue {
        let entries = Pool.agents(costing: cost)
        guard case let .object(members) = Pool.file(entries),
              let place = members.firstIndex(where: { $0.0 == "agents" }),
              case let .array(agents) = members[place].1
        else { return Pool.file(entries) }
        var changed = members
        changed[place] = ("agents", .array(agents + [entry]))
        return .object(changed)
    }

    static func last(
        key: JSONValue = "abcd",
        name: JSONValue = "Last Entry",
        kind: JSONValue = "agent",
        sessionRoot: JSONValue = true,
        match: JSONValue = [File.signature(id: "com.example.last")],
        modelHosts: JSONValue = [],
        defaultScope: JSONValue = "coding-agent"
    ) -> JSONValue {
        File.entry(
            key: key,
            name: name,
            kind: kind,
            sessionRoot: sessionRoot,
            match: match,
            modelHosts: modelHosts,
            defaultScope: defaultScope
        )
    }

    @Test func `a key is counted after its own rule, the entry's texts and its kind, and before the rest`() {
        /// The refusal for a file with 3 bytes of room, then this entry, whose key of 4 bytes costs 6.
        func refusal(_ entry: JSONValue) -> RegistryRefusal? {
            File.refusal(Self.file(costing: Self.limit - 3, then: entry))
        }
        #expect(refusal(Self.last()) == .tooCostlyForTable)
        #expect(refusal(Self.last(key: "Abcd")) == .badKey)
        #expect(refusal(Self.last(name: "")) == .badDisplayText)
        #expect(refusal(Self.last(kind: "system")) == .unknownValue)
        // Then the rest of the entry is never looked at.
        #expect(refusal(Self.last(sessionRoot: "yes")) == .tooCostlyForTable)
        #expect(refusal(Self.last(match: [])) == .tooCostlyForTable)
        #expect(refusal(Self.last(modelHosts: ["Bad.Example"])) == .tooCostlyForTable)
        #expect(refusal(Self.last(defaultScope: "trusted")) == .tooCostlyForTable)
        // An app's key costs nothing, so the same entry as an app reads.
        #expect(refusal(Self.last(kind: "app", sessionRoot: false, defaultScope: "model-only")) == nil)
    }

    @Test func `the cost is refused before the entry is checked against those before it`() {
        func refusal(_ entry: JSONValue, room: Int) -> RegistryRefusal? {
            File.refusal(Self.file(costing: Self.limit - room, then: entry))
        }
        // The key of the first filler entry again: the cost is reached before the repeat is looked for.
        let repeatedKey = Self.last(key: .string(Pool.agents(costing: Self.limit - 3)[0].key))
        #expect(refusal(repeatedKey, room: 3) == .tooCostlyForTable)
        // A rule that the first filler entry already has.
        let repeatedRule = Self.last(match: [File.signature(id: "com.example.pool0")])
        #expect(refusal(repeatedRule, room: 3) == .tooCostlyForTable)
        // With room for the key, each is refused for what it is.
        let roomyKey = Self.last(key: .string(Pool.agents(costing: Self.limit - 100)[0].key))
        #expect(refusal(roomyKey, room: 100) == .repeatedKey)
        #expect(refusal(repeatedRule, room: 100) == .repeatedSignature)
    }

    @Test func `the entry's host count and each host's own rules come before the host's cost`() {
        // Room for the key (6) and one host of 10 bytes (12), and one byte more.
        let base = Self.limit - 6 - 12 - 1
        let fits = Self.last(modelHosts: ["aa.example"])
        #expect(File.refusal(Self.file(costing: base, then: fits)) == nil)
        let tooMany = Self.last(modelHosts: .array((0 ..< 17).map { .string("h\($0).example") }))
        #expect(File.refusal(Self.file(costing: base, then: tooMany)) == .tooManyHosts)
        let badHost = Self.last(modelHosts: ["aa.example", "Bb.example"])
        #expect(File.refusal(Self.file(costing: base, then: badHost)) == .badHost)
        let repeated = Self.last(modelHosts: ["aa.example", "aa.example"])
        #expect(File.refusal(Self.file(costing: base, then: repeated)) == .repeatedHost)
        let another = Self.last(modelHosts: ["aa.example", "bb.example"])
        #expect(File.refusal(Self.file(costing: base, then: another)) == .tooCostlyForTable)
    }

    @Test func `a host an earlier entry listed costs nothing more`() throws {
        // A file at the limit whose first agent lists `shared`; then an app that lists it again.
        let shared = Pool.host("shared", length: 100)
        let first = Pool.Entry(key: "first", hosts: [shared])
        let entries = [first] + Pool.agents(costing: Self.limit - Pool.cost([first]))
        let again = Pool.Entry(key: "again", kind: "app", hosts: [shared])
        let registry = try File.read(Pool.file(entries + [again]))
        #expect(registry.tablePoolBytes == Self.limit)
        // A host of its own, or an agent's key, would pass the limit.
        let own = Pool.Entry(key: "again", kind: "app", hosts: [shared, "own.example"])
        #expect(File.refusal(Pool.file(entries + [own])) == .tooCostlyForTable)
        let agent = Pool.Entry(key: "again", hosts: [shared])
        #expect(File.refusal(Pool.file(entries + [agent])) == .tooCostlyForTable)
    }

    // MARK: The reader's count against the rule

    /// A registry drawn from a seed: agents, bots and apps with keys of 3 to 64 bytes and up to 16 hosts each, drawn
    /// from a small pool so that entries often share one.
    static func randomEntries(seed: UInt64) -> [Pool.Entry] {
        var random = SeededGenerator(state: seed)
        let pool = (0 ..< 24).map { Pool.host("p\($0)", length: 5 + random.below(249)) }
        return (0 ..< random.below(21)).map { place in
            let kind = ["agent", "bot", "app"][random.below(3)]
            var hosts: [String] = []
            for _ in 0 ..< random.below(RegistryLimits.modelHosts + 1) {
                let host = pool[random.below(pool.count)]
                if !hosts.contains(host) {
                    hosts.append(host)
                }
            }
            let prefix = "r\(place)-"
            return Pool.Entry(
                key: Pool.key(prefix, length: prefix.utf8.count + random.below(RegistryLimits.keyBytes - 3)),
                kind: kind,
                hosts: hosts
            )
        }
    }

    /// For random registries, what the reader counts as it reads is the rule worked out again from the entries
    /// (`tablePoolBytes`), and the rule written a third time here: filled to the limit by that count, the file reads,
    /// and one byte more is refused. `SIGHT_FUZZ_SEED` sets the first seed and `SIGHT_FUZZ_COUNT` the number.
    @Test func `for random registries the reader's count is the cost worked out again`() throws {
        let environment = ProcessInfo.processInfo.environment
        let first = environment["SIGHT_FUZZ_SEED"].flatMap { UInt64($0) } ?? 0
        let count = environment["SIGHT_FUZZ_COUNT"].flatMap { Int($0) } ?? 100
        var shared = 0
        for seed in first ..< first + UInt64(count) {
            let entries = Self.randomEntries(seed: seed)
            let registry = try File.read(Pool.file(entries))
            #expect(registry.tablePoolBytes == Pool.cost(entries), "seed \(seed)")
            if entries.flatMap(\.hosts).count > Set(entries.flatMap(\.hosts)).count {
                shared += 1
            }
            let room = Self.limit - registry.tablePoolBytes
            let full = try File.read(Pool.file(entries + Pool.agents(costing: room)))
            #expect(full.tablePoolBytes == Self.limit, "seed \(seed)")
            let over = Pool.file(entries + Pool.agents(costing: room + 1))
            #expect(File.refusal(over) == .tooCostlyForTable, "seed \(seed)")
        }
        // Enough of the draws share a host between entries for the count of each string once to be tested.
        #expect(shared * 2 > count)
    }
}
