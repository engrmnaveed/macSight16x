// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import Testing

/// A registry drawn from a seed, out of small pools so that rules often collide and records often match.
struct RandomRegistry {
    struct Rule {
        var isSignature: Bool
        /// The team, or the folder.
        var first: String
        /// The signing identifier, or the file name.
        var second: String
    }

    struct Entry {
        var key: String
        var isSessionRoot: Bool
        var kind: String
        var rules: [Rule]
    }

    static let teams = ["EXAMPLETM1", "EXAMPLETM2", "EXAMPLETK1"]
    static let identifiers = ["com.example.agent", "com.example.Kit", "com.example.worker"]
    static let folders = ["/opt/example/bin", "/opt/Example/bin", "/Users/Shared/example/bin"]
    static let names = ["example-agent", "Kit", "Example Agent"]

    let seed: UInt64
    var entries: [Entry] = []

    init(seed: UInt64) {
        self.seed = seed
        var random = SeededGenerator(state: seed)
        let count = 1 + random.below(10)
        for index in 0 ..< count {
            var rules: [Rule] = []
            for _ in 0 ..< 1 + random.below(3) {
                let isSignature = random.chance(50)
                rules.append(Rule(
                    isSignature: isSignature,
                    first: isSignature ? Self.teams[random.below(3)] : Self.folders[random.below(3)],
                    second: isSignature ? Self.identifiers[random.below(3)] : Self.names[random.below(3)]
                ))
            }
            let kind = ["agent", "bot", "app"][random.below(3)]
            entries.append(Entry(
                key: "agent-\(index)",
                isSessionRoot: kind != "app" && random.chance(80),
                kind: kind,
                rules: rules
            ))
        }
    }

    /// Whether two rules claim one signature, or one path ignoring the letter case of ASCII letters.
    var hasRepeat: Bool {
        let rules = entries.flatMap(\.rules)
        let signatures = rules.filter(\.isSignature).map { $0.first + " " + $0.second }
        let paths = rules.filter { !$0.isSignature }.map { ($0.first + "/" + $0.second).lowercased() }
        return Set(signatures).count != signatures.count || Set(paths).count != paths.count
    }

    func file(order: [Int]? = nil) -> JSONValue {
        let ordered = (order ?? Array(entries.indices)).map { entries[$0] }
        return File.file(agents: .array(ordered.map { entry in
            File.entry(
                key: .string(entry.key),
                kind: .string(entry.kind),
                sessionRoot: .bool(entry.isSessionRoot),
                match: .array(entry.rules.map { rule in
                    rule.isSignature
                        ? File.signature(team: .string(rule.first), id: .string(rule.second))
                        : File.path(directory: .string(rule.first), name: .string(rule.second))
                }),
                modelHosts: []
            )
        }))
    }

    /// Observed text as bytes, or `nil` if it was cut or is not ASCII: such text matches nothing.
    static func plainBytes(_ text: ObservedString) -> [UInt8]? {
        text.isTruncated || text.untrusted.utf8.contains { $0 >= 0x80 } ? nil : Array(text.untrusted.utf8)
    }

    /// The team of a signature that can be trusted: anchored to Apple, not ad hoc, naming a team.
    static func trustedTeam(_ signing: SigningIdentity?) -> ObservedString? {
        guard let signing, signing.validity == .anchoredToApple, !signing.isAdHoc,
              let team = signing.teamIdentifier, !team.untrusted.isEmpty
        else { return nil }
        return team
    }

    /// The answer the rules give, worked out the slow way over every rule, with plain byte arrays.
    func reference(_ process: ObservedProcess) -> (key: String, rule: MatchRule)? {
        var signing: SigningIdentity?
        if case let .known(known) = process.signing {
            signing = known
        }
        guard signing?.isPlatformBinary != true else { return nil }
        let team = Self.trustedTeam(signing)
        let teamBytes = team.flatMap(Self.plainBytes)
        let identifierBytes = signing.flatMap { Self.plainBytes($0.signingIdentifier) }
        var pathBytes: [UInt8]?
        if case let .known(text) = process.executablePath {
            pathBytes = Self.plainBytes(text)
        }

        var bySignature: [String] = []
        var byPath: [String] = []
        for entry in entries {
            let ownTeams = entry.rules.filter(\.isSignature).map { Array($0.first.utf8) }
            // Validly signed by a team, and the entry knows its own: another team's program is not this one.
            let anotherTeam = team != nil && !ownTeams.isEmpty && !ownTeams.contains { $0 == teamBytes }
            for rule in entry.rules {
                let first = Array(rule.first.utf8)
                let second = Array(rule.second.utf8)
                if rule.isSignature, teamBytes == first, identifierBytes == second {
                    bySignature.append(entry.key)
                }
                if !rule.isSignature, !anotherTeam, pathBytes == first + Array("/".utf8) + second {
                    byPath.append(entry.key)
                }
            }
        }
        if let key = bySignature.first {
            return (key, .codeSignature)
        }
        return byPath.first.map { ($0, .executablePath) }
    }

    /// A record drawn from the same pools, with look-alikes, cuts and every kind of signature check.
    static func record(using random: inout SeededGenerator) -> ObservedProcess {
        func lookAlike(_ text: String) -> ObservedString {
            switch random.below(12) {
            case 0: ObservedString(text.replacingOccurrences(of: "K", with: "\u{212A}"))
            case 1: ObservedString(text + " ")
            case 2: ObservedString(text.lowercased())
            case 3: Record.truncated(text)
            case 4: ObservedString(text.replacingOccurrences(of: "a", with: "\u{0430}"))
            default: ObservedString(text)
            }
        }
        let path: Observed<ObservedString> = random.chance(10)
            ? .unknown(.notReported)
            : .known(lookAlike(folders[random.below(3)] + "/" + names[random.below(3)]))
        let signing: Observed<SigningIdentity> = random.chance(10)
            ? .unknown(.notReported)
            : .known(SigningIdentity(
                signingIdentifier: lookAlike(identifiers[random.below(3)]),
                teamIdentifier: random.chance(10)
                    ? nil
                    : random.chance(5) ? ObservedString("") : lookAlike(teams[random.below(3)]),
                isPlatformBinary: random.chance(10),
                isAdHoc: random.chance(15),
                validity: SignatureValidity.allCases[random.below(SignatureValidity.allCases.count)]
            ))
        return Record.process(path: path, signing: signing)
    }
}

@Suite("Random registries against a slow reference")
struct RegistryPropertyTests {
    static let seeds: Range<UInt64> = 0 ..< 400
    static let recordsPerRegistry = 150

    @Test func `the matcher gives the strongest kind that matches, as the reference does, in any order`() {
        var mismatches: [String] = []
        var refusedWithoutRepeat: [UInt64] = []
        var seen: Set<String> = []
        for seed in Self.seeds {
            let registry = RandomRegistry(seed: seed)
            let refusal = File.refusal(registry.file())
            if registry.hasRepeat {
                if refusal != .repeatedSignature, refusal != .repeatedPath {
                    mismatches.append("seed \(seed): a file with a repeated rule was not refused for it")
                }
                seen.insert("refused")
                continue
            }
            guard refusal == nil, let matcher = try? File.matcher(registry.file()) else {
                refusedWithoutRepeat.append(seed)
                continue
            }
            var random = SeededGenerator(state: seed &+ 0x5EED)
            let order = Array(registry.entries.indices).shuffled(using: &random)
            guard let shuffled = try? File.matcher(registry.file(order: order)) else {
                mismatches.append("seed \(seed): the same entries in another order were refused")
                continue
            }
            for _ in 0 ..< Self.recordsPerRegistry {
                let process = RandomRegistry.record(using: &random)
                let expected = registry.reference(process)
                let found = matcher.recognize(process)
                if found?.entry.key.rawValue != expected?.key || found?.rule != expected?.rule {
                    mismatches.append("seed \(seed): the matcher and the reference differ")
                }
                if shuffled.recognize(process) != found {
                    mismatches.append("seed \(seed): the order of the entries changed the answer")
                }
                let root = found
                    .flatMap { $0.entry.isSessionRoot ? AgentMatch(agent: $0.entry.key, rule: $0.rule) : nil }
                if matcher.sessionRoot(process) != root {
                    mismatches.append("seed \(seed): sessionRoot disagrees with recognize")
                }
                seen.insert(expected.map { "\($0.rule)" } ?? "none")
            }
        }

        #expect(refusedWithoutRepeat.isEmpty, "seeds refused with no repeated rule: \(refusedWithoutRepeat.prefix(5))")
        #expect(mismatches.isEmpty, "\(mismatches.prefix(5))")
        #expect(seen == ["refused", "codeSignature", "executablePath", "none"])
    }

    @Test func `the reference itself refuses a path match for a program another team signed`() throws {
        // A check of the check: the reference states the rule the matcher is held to.
        var registry = RandomRegistry(seed: 0)
        registry.entries = [RandomRegistry.Entry(key: "agent-0", isSessionRoot: true, kind: "agent", rules: [
            RandomRegistry.Rule(isSignature: true, first: "EXAMPLETM1", second: "com.example.agent"),
            RandomRegistry.Rule(isSignature: false, first: "/opt/example/bin", second: "example-agent"),
        ])]
        let other = Record.at("/opt/example/bin/example-agent", Record.signing(team: "EXAMPLETM2"))
        let unsigned = Record.at("/opt/example/bin/example-agent")

        #expect(registry.reference(other) == nil)
        #expect(registry.reference(unsigned)?.rule == .executablePath)
        #expect(try File.matcher(registry.file()).recognize(other) == nil)
    }
}
