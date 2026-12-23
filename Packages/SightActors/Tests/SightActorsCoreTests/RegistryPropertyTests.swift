// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import Testing

/// A registry drawn from a seed, out of small pools so that records often match its rules.
///
/// Rules are dealt from a shuffled pool, each at most once, so a file is always one that reads: no two rules claim
/// one signature or one path. A file that repeats a rule is made on purpose, by `repeatingARule`. Records are drawn
/// from the registry's own rules, so that many of them are named by one entry's signature rule and by another entry's
/// path rule: the records on which the order of the kinds, signature before path, shows.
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

    static let teams = ["EXAMPLETM1", "EXAMPLETM2", "EXAMPLETM3", "EXAMPLETK1"]
    static let identifiers = ["com.example.agent", "com.example.Kit", "com.example.worker", "com.example.agent.helper"]
    /// The first folder is also written `/opt/Example/bin`, which is the same file on the Mac's usual volume.
    static let folders = ["/opt/example/bin", "/opt/example/tools", "/opt/example/extras"]
    static let names = ["example-agent", "Kit", "Example Agent", "worker"]

    let seed: UInt64
    var entries: [Entry] = []

    init(seed: UInt64) {
        self.seed = seed
        var random = SeededGenerator(state: seed)
        // Every signature rule, and every path rule once, with the one folder that has two spellings written in one
        // of them. Shuffled, then dealt out, so that no rule is dealt twice.
        var pool: [Rule] = []
        for team in Self.teams {
            for identifier in Self.identifiers {
                pool.append(Rule(isSignature: true, first: team, second: identifier))
            }
        }
        let spelling = random.chance(50) ? "/opt/Example/bin" : "/opt/example/bin"
        for folder in Self.folders {
            for name in Self.names {
                pool.append(Rule(
                    isSignature: false,
                    first: folder == Self.folders[0] ? spelling : folder,
                    second: name
                ))
            }
        }
        pool.shuffle(using: &random)

        let count = 2 + random.below(9)
        for index in 0 ..< count where !pool.isEmpty {
            var rules: [Rule] = []
            for _ in 0 ..< 1 + random.below(3) {
                if let rule = pool.popLast() {
                    rules.append(rule)
                }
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

    /// The same registry with one rule of it written a second time in an entry, as it is or, for a path, in other
    /// letters, and the refusal a file of it must get.
    func repeatingARule(using random: inout SeededGenerator) -> (registry: RandomRegistry, refusal: RegistryRefusal) {
        var registry = self
        let source = registry.entries[random.below(registry.entries.count)]
        var rule = source.rules[random.below(source.rules.count)]
        if !rule.isSignature, random.chance(50) {
            rule.first = rule.first.uppercased()
            rule.second = rule.second.uppercased()
        }
        registry.entries[random.below(registry.entries.count)].rules.append(rule)
        return (registry, rule.isSignature ? .repeatedSignature : .repeatedPath)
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

    /// The answer the rules give: the strongest kind that matches, and the first entry of the file that it names.
    func reference(_ process: ObservedProcess) -> (key: String, rule: MatchRule)? {
        let found = matches(process)
        if let key = found.bySignature.first {
            return (key, .codeSignature)
        }
        return found.byPath.first.map { ($0, .executablePath) }
    }

    /// Whether a record is one on which putting the path rules before the signature rules would change the answer:
    /// one entry's signature rule names it, and another entry's path rule names it too.
    func tellsKindsApart(_ process: ObservedProcess) -> Bool {
        let found = matches(process)
        guard let signature = found.bySignature.first, let path = found.byPath.first else { return false }
        return signature != path
    }

    /// Every entry the rules name for a record, by a signature rule and by a path rule, in the order of the file,
    /// worked out the slow way over every rule, with plain byte arrays.
    func matches(_ process: ObservedProcess) -> (bySignature: [String], byPath: [String]) {
        var signing: SigningIdentity?
        if case let .known(known) = process.signing {
            signing = known
        }
        // Only Apple's own signature shows that a program is part of macOS: the flag alone is what the file says.
        if let signing, signing.isPlatformBinary, signing.validity == .anchoredToApple {
            return ([], [])
        }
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
        return (bySignature, byPath)
    }

    /// A record, most of them from this registry's own rules and a quarter of those with a look-alike, a cut or a
    /// letter case, in every kind of signature check. Mostly the team and signing identifier of one rule, and the
    /// path of another, so that a record is often named twice: by one entry's signature rule and by another entry's
    /// path rule.
    func record(using random: inout SeededGenerator) -> ObservedProcess {
        func lookAlike(_ text: String) -> ObservedString {
            switch random.below(24) {
            case 0: ObservedString(text.replacingOccurrences(of: "K", with: "\u{212A}"))
            case 1: ObservedString(text + " ")
            case 2: ObservedString(text.lowercased())
            case 3: Record.truncated(text)
            case 4: ObservedString(text.replacingOccurrences(of: "a", with: "\u{0430}"))
            case 5: ObservedString(text.uppercased())
            default: ObservedString(text)
            }
        }
        let rules = entries.flatMap(\.rules)
        let signatureRules = rules.filter(\.isSignature)
        let pathRules = rules.filter { !$0.isSignature }
        func pooled<Value>(_ values: [Value]) -> Value {
            values[random.below(values.count)]
        }

        var folder = pooled(Self.folders + ["/opt/Example/bin"])
        var name = pooled(Self.names)
        if !pathRules.isEmpty, random.chance(70) {
            let rule = pooled(pathRules)
            (folder, name) = (rule.first, rule.second)
        }
        var team = pooled(Self.teams)
        var identifier = pooled(Self.identifiers)
        if !signatureRules.isEmpty, random.chance(70) {
            let rule = pooled(signatureRules)
            (team, identifier) = (rule.first, rule.second)
        }

        let path: Observed<ObservedString> = random.chance(10)
            ? .unknown(.notReported)
            : .known(lookAlike(folder + "/" + name))
        let signing: Observed<SigningIdentity> = random.chance(10)
            ? .unknown(.notReported)
            : .known(SigningIdentity(
                signingIdentifier: lookAlike(identifier),
                teamIdentifier: random.chance(10)
                    ? nil
                    : random.chance(5) ? ObservedString("") : lookAlike(team),
                isPlatformBinary: random.chance(8),
                isAdHoc: random.chance(10),
                validity: random.chance(70)
                    ? .anchoredToApple
                    : SignatureValidity.allCases[random.below(SignatureValidity.allCases.count)]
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
        var skipped: [UInt64] = []
        var seen: Set<String> = []
        var records = 0
        var tellingKindsApart = 0
        for seed in Self.seeds {
            let registry = RandomRegistry(seed: seed)
            guard !registry.hasRepeat, let matcher = try? File.matcher(registry.file()) else {
                skipped.append(seed)
                continue
            }
            var random = SeededGenerator(state: seed &+ 0x5EED)
            let order = Array(registry.entries.indices).shuffled(using: &random)
            guard let shuffled = try? File.matcher(registry.file(order: order)) else {
                mismatches.append("seed \(seed): the same entries in another order were refused")
                continue
            }
            for _ in 0 ..< Self.recordsPerRegistry {
                let process = registry.record(using: &random)
                let expected = registry.reference(process)
                records += 1
                if registry.tellsKindsApart(process) {
                    tellingKindsApart += 1
                }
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

        print("Registries: \(Self.seeds.count), \(skipped.count) skipped; records: \(records), "
            + "\(tellingKindsApart) named by one entry's signature rule and another's path rule")
        #expect(skipped.isEmpty, "seeds skipped, though no rule is repeated in them: \(skipped.prefix(5))")
        #expect(tellingKindsApart * 20 >= records, "\(tellingKindsApart) of \(records) records tell the kinds apart")
        #expect(mismatches.isEmpty, "\(mismatches.count) mismatches, the first: \(mismatches.prefix(5))")
        #expect(seen == ["codeSignature", "executablePath", "none"])
    }

    @Test func `a file that writes one rule twice is refused for it, however it is written`() {
        var refusals: [String: Int] = [:]
        var mismatches: [String] = []
        for seed in Self.seeds {
            var random = SeededGenerator(state: seed &+ 0xBEEF)
            let (registry, expected) = RandomRegistry(seed: seed).repeatingARule(using: &random)
            let refusal = File.refusal(registry.file())
            if refusal != expected {
                mismatches.append("seed \(seed): \(String(describing: refusal)), not \(expected)")
            }
            refusals["\(expected)", default: 0] += 1
        }

        #expect(mismatches.isEmpty, "\(mismatches.prefix(5))")
        #expect(refusals.keys.sorted() == ["repeatedPath", "repeatedSignature"], "\(refusals)")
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
