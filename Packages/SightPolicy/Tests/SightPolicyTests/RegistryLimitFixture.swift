// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
@testable import SightPolicy

/// Registry files for the decision table's pool (M3-22): made to cost the pool an exact number of bytes as the
/// registry's reader counts it, or drawn at random. Keys start with a prefix of their own and hosts with a label of
/// their own, so nothing in one file repeats unless it is meant to.
enum RegistryLimitFile {
    /// One entry, as far as the pool is concerned. Its name and rule are made from its place in the file.
    struct Entry {
        var key: String
        var kind = "agent"
        var hosts: [String] = []
        var defaultScope = "coding-agent"
    }

    /// What the Coding agent preset's three categories cost the pool: `code-hosting`, `package-registries` and
    /// `documentation`, each with two bytes more. A registry that gives an agent or a bot that preset adds them.
    static let codingAgentPresetBytes = (12 + 2) + (18 + 2) + (13 + 2)

    /// The most an agent can cost: a key of 64 bytes and 16 hosts of 253 bytes.
    static let mostPerAgent = (RegistryLimits.keyBytes + 2) + RegistryLimits.modelHosts * (HostName.maximumBytes + 2)

    /// The cost of `entries` by the rule, written out again: each agent's and bot's key, and each host once, with two
    /// bytes more.
    static func cost(_ entries: [Entry]) -> Int {
        let keys = entries.filter { $0.kind != "app" }.reduce(0) { $0 + $1.key.utf8.count + 2 }
        let hosts = Set(entries.flatMap(\.hosts)).reduce(0) { $0 + $1.utf8.count + 2 }
        return keys + hosts
    }

    /// A key of exactly `length` bytes that starts with `prefix`.
    static func key(_ prefix: String, length: Int) -> String {
        prefix + String(repeating: "a", count: length - prefix.utf8.count)
    }

    /// Agents on the Coding agent preset that cost exactly `cost` bytes, `cost` 0 or at least 6, with the longest
    /// keys and hosts they may have: the fewest entries.
    static func agents(costing cost: Int, tag: String = "zf") -> [Entry] {
        var left = cost
        var values: [Int] = []
        while left > mostPerAgent {
            let value = min(mostPerAgent, left - 6)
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
            let hostCost = value - keyCost
            let count = (hostCost + HostName.maximumBytes + 1) / (HostName.maximumBytes + 2)
            let hosts = (0 ..< count).map { number in
                let share = hostCost / count + (number < hostCost % count ? 1 : 0)
                return KnowledgeBaseLimitFile.name("\(prefix)x\(number)", length: share - 2)
            }
            return Entry(key: key(prefix, length: keyCost - 2), hosts: hosts)
        }
    }

    /// The registry that takes the most of the table: as many agents as a file may list, each with a key of 64 bytes
    /// and 16 model hosts, all on one preset, that cost the pool the registry's whole share. Most of the hosts are
    /// short and listed by every agent, since the file's own size does not let every agent list long ones.
    static func most(on preset: RegistryEntry.ScopePreset) -> [Entry] {
        let count = RegistryLimits.entries
        let short = (0 ..< RegistryLimits.modelHosts).map { "m\($0).example" }
        let left = RegistryLimits.tablePoolBytes - count * (RegistryLimits.keyBytes + 2)
            - short.reduce(0) { $0 + $1.utf8.count + 2 }
        let long = PolicyLimit.parts(of: left, most: HostName.maximumBytes + 2).enumerated().map { place, part in
            KnowledgeBaseLimitFile.name("q\(place)", length: part - 2)
        }
        return (0 ..< count).map { place in
            Entry(
                key: key("zq\(place)-", length: RegistryLimits.keyBytes),
                hosts: place < long.count ? [long[place]] + short.dropLast() : short,
                defaultScope: preset.rawValue
            )
        }
    }

    /// A registry drawn from a seed: up to 24 agents, bots and apps on any preset, with keys of 3 to 64 bytes and up
    /// to 16 hosts each, drawn from 32 so that entries often share one.
    static func random(seed: UInt64) -> [Entry] {
        var random = TableRandom(seed: seed)
        let pool = (0 ..< 32).map { KnowledgeBaseLimitFile.name("p\($0)", length: 5 + random.below(249)) }
        return (0 ..< random.below(25)).map { place in
            var hosts: [String] = []
            for _ in 0 ..< random.below(RegistryLimits.modelHosts + 1) {
                let host = random.pick(pool)
                if !hosts.contains(host) {
                    hosts.append(host)
                }
            }
            let prefix = "r\(place)-"
            return Entry(
                key: key(prefix, length: prefix.utf8.count + random.below(RegistryLimits.keyBytes - 3)),
                kind: random.pick(["agent", "bot", "app"]),
                hosts: hosts,
                defaultScope: random.pick(RegistryEntry.ScopePreset.allCases).rawValue
            )
        }
    }

    /// The file of these entries, in this order, each with a signature rule of its own.
    static func text(_ entries: [Entry]) -> String {
        let agents = entries.enumerated().map { place, entry in
            let hosts = entry.hosts.map { "\"\($0)\"" }.joined(separator: ",")
            return """
            {"key":"\(entry.key)","name":"Pool Entry \(place)","vendor":"Example Vendor",\
            "kind":"\(entry.kind)","surface":"cli","sessionRoot":\(entry.kind != "app"),\
            "match":[{"kind":"codeSignature","teamId":"EXAMPLETM1","signingId":"com.example.pool\(place)"}],\
            "modelHosts":[\(hosts)],"defaultScope":"\(entry.defaultScope)"}
            """
        }
        return """
        {"schema":1,"kind":"agents","sequence":9,"updated":"2026-12-16","agents":[\(agents.joined(separator: ","))]}
        """
    }

    static func registry(_ entries: [Entry]) throws(RegistryRefusal) -> AgentRegistry {
        try AgentRegistry(decoding: Array(text(entries).utf8))
    }
}
