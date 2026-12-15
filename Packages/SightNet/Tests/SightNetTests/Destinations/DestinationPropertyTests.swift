// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightNet
import Testing

/// The lookup against a plain reference that scans every domain of every service, over seeded random files with
/// domains nested across services and hosts built from their labels (destinations.md §6.4).
///
/// Each file is made from its own seed, the first seed plus its place in the run, so a failure names the one seed that
/// makes it. `SIGHT_FUZZ_SEED` sets the first seed and `SIGHT_FUZZ_COUNT` the number of files; to repeat one, set the
/// seed a failure names and a count of 1.
@Suite("Knowledge base lookup against a reference")
struct DestinationPropertyTests {
    static let defaultCount = 400
    static let hostsPerFile = 120

    /// One domain as the generator listed it, for the reference.
    struct Listed {
        let service: Int
        let domain: String
        let isShared: Bool
    }

    /// A random file that the reader must read, and what it lists.
    struct RandomFile {
        let services: [FixtureJSON]
        let listed: [Listed]
        /// Each service as listed.
        let lists: [ServiceList]
        /// Domains the generator made that nest within their service as the reader refuses, left out of the file.
        let refusedNestings: [Nesting]

        /// Labels to build names from: plain, with digits and hyphens, and two that look like others.
        static let labels = ["a", "b", "api", "cdn", "code", "eu", "x1", "w-2", "models", "static", "0day", "aa"]
        /// Registrable bases under the fixture list's ICANN endings, and names under its private endings, which may
        /// only be shared.
        static let bases = ["one.example", "two.example", "three.test", "four.test", "co-op.example"]
        static let privateBases = ["pages.example", "cdn.test"]

        init(seed: UInt64) {
            var random = KnowledgeRandom(state: seed)
            let serviceCount = 1 + random.below(12)
            var perService: [[(String, Bool)]] = Array(repeating: [], count: serviceCount)
            var refused: [(place: Int, nesting: Nesting)] = []
            var all: Set<String> = []
            let attempts = serviceCount * (1 + random.below(6))
            for _ in 0 ..< attempts {
                let service = random.below(serviceCount)
                let (name, isShared) = Self.name(near: perService[service], using: &random)
                // A private ending itself is a public suffix, which only a shared list may hold, and then only a name
                // under it.
                guard !Self.privateBases.contains(name) else { continue }
                // No repeat in the file. Within one service, only an own domain under a shared one is listed; the
                // other nestings are kept apart, for the test that adds each to the file it was left out of.
                guard all.insert(name).inserted else { continue }
                let kinds = NestingKind.kinds(of: name, isShared: isShared, among: perService[service])
                if let kind = kinds.first(where: { $0 != .ownUnderShared }) {
                    refused.append((service, Nesting(service: -1, domain: name, isShared: isShared, kind: kind)))
                    continue
                }
                perService[service].append((name, isShared))
            }
            var lists: [ServiceList] = []
            var listed: [Listed] = []
            var placeInFile: [Int: Int] = [:]
            for (place, names) in perService.enumerated() {
                var domains = names.filter { !$0.1 }.map(\.0)
                let shared = names.filter(\.1).map(\.0)
                // Every service lists at least one domain of its own.
                if domains.isEmpty {
                    let own = "own\(place).example"
                    guard !all.contains(own) else { continue }
                    domains = [own]
                    all.insert(own)
                }
                guard domains.count <= DestinationLimits.domains, shared.count <= DestinationLimits.sharedDomains else {
                    continue
                }
                placeInFile[place] = lists.count
                listed += domains.map { Listed(service: lists.count, domain: $0, isShared: false) }
                listed += shared.map { Listed(service: lists.count, domain: $0, isShared: true) }
                lists.append(ServiceList(key: "service-\(place)", domains: domains, shared: shared))
            }
            self.lists = lists
            services = lists.map(Self.service)
            self.listed = listed
            refusedNestings = refused.compactMap { place, nesting in
                placeInFile[place].map { nesting.placed(at: $0) }
            }
        }

        /// A name for a domain and whether it is shared: one of a service's own names with a label put in front or its
        /// first label taken off, so that names nest within a service in every way; or a name from the bases, with
        /// labels in front.
        static func name(
            near mine: [(String, Bool)],
            using random: inout KnowledgeRandom
        ) -> (name: String, isShared: Bool) {
            if !mine.isEmpty, random.chance(25) {
                let near = random.pick(mine).0
                let labels = near.split(separator: ".")
                let name = labels.count > 2 && random.chance(50)
                    ? labels.dropFirst().joined(separator: ".") : random.pick(Self.labels) + "." + near
                return (name, random.chance(40))
            }
            let isShared = random.chance(15)
            var name = isShared && random.chance(60) ? random.pick(Self.privateBases) : random.pick(Self.bases)
            // A shared domain under a private ending needs a label of its own in front.
            let extra = (isShared && Self.privateBases.contains(name) ? 1 : 0) + random.below(3)
            for _ in 0 ..< extra {
                name = random.pick(Self.labels) + "." + name
            }
            return (name, isShared)
        }

        static func service(_ list: ServiceList) -> FixtureJSON {
            KnowledgeFile.service(
                key: .string(list.key),
                domains: .array(list.domains.map { .string($0) }),
                sharedDomains: .array(list.shared.map { .string($0) })
            )
        }

        /// The same services in another order.
        func shuffled(seed: UInt64) -> [FixtureJSON] {
            var random = KnowledgeRandom(state: seed ^ 0x5348_5546)
            return services.shuffled(using: &random)
        }

        /// Hosts to look up: names under and beside the listed domains, in other case and with a final dot, near
        /// misses, look-alikes, addresses and text that is no name.
        func hosts(seed: UInt64, count: Int) -> [String] {
            var random = KnowledgeRandom(state: seed ^ 0x484F_5354)
            var hosts: [String] = []
            for _ in 0 ..< count {
                var host = Self.host(near: listed.isEmpty ? "one.example" : random.pick(listed).domain, using: &random)
                if random.chance(30) {
                    host = String(host.map { random.chance(30) ? Character($0.uppercased()) : $0 })
                }
                if random.chance(15) {
                    host += "."
                }
                hosts.append(host)
            }
            return hosts
        }

        /// A host made from a listed domain: under it, beside it, cut, with a look-alike or other text in front, or
        /// something else entirely.
        static func host(near base: String, using random: inout KnowledgeRandom) -> String {
            var host = base
            switch random.below(10) {
            case 0 ... 3:
                for _ in 0 ..< random.below(4) {
                    host = random.pick(Self.labels) + "." + host
                }
            case 4:
                host = random.pick(Self.labels) + host
            case 5:
                host = host + "." + random.pick(Self.bases)
            case 6:
                host = String(host.dropFirst(1 + random.below(max(1, host.count - 1))))
            case 7:
                host = random.pick([
                    "\u{0430}",
                    "\u{FF0E}",
                    "\u{3002}",
                    "\u{212A}",
                    "\u{0131}",
                    " ",
                    ":443",
                    "..",
                    "\u{0}",
                    "_",
                    "-",
                ]) + host
            case 8:
                host = random.pick([
                    "192.0.2.7",
                    "203.0.113.9",
                    "::1",
                    "[2001:db8::1]",
                    "0x7f000001",
                    "localhost",
                    "example",
                    "test",
                    "co.example",
                    "x.wild.example",
                    "www.wild.example",
                ])
            default:
                host = random.pick(Self.labels) + "." + random.pick(Self.privateBases)
            }
            return host
        }
    }

    /// The answer as text: the service's key, its matched domain and whether shared; the registrable domain; or no
    /// name.
    static func answer(_ lookup: DestinationLookup) -> String {
        DestinationLookupTests.answer(lookup)
    }

    /// The reference: the host made a name by the one rule, then every listed domain compared with it as text, the
    /// longest that the name equals or ends with after a dot.
    static func reference(_ text: String, file: RandomFile, suffixes: PublicSuffixList) -> String {
        guard let host = HostName(ObservedString(text)) else { return "not a host name" }
        let name = host.untrusted
        var best: Listed?
        for listed in file.listed where isWithin(name, listed.domain) {
            if best.map({ listed.domain.utf8.count > $0.domain.utf8.count }) ?? true {
                best = listed
            }
        }
        guard let best else {
            return answer(.notRecognized(suffixes.registrableDomain(of: host, in: .icannAndPrivate)))
        }
        return "service-\(keyNumber(file, best.service)) via \(best.domain)" + (best.isShared ? ", shared" : "")
    }

    /// The kind of an answer, to count how often each was reached.
    static func kind(of answer: String) -> String {
        if answer.hasPrefix("service-") {
            return answer.hasSuffix(", shared") ? "named through a shared domain" : "named"
        }
        return answer.hasPrefix("not recognized") ? "not recognized" : answer
    }

    /// Whether `name` is `domain` or ends with a dot followed by it, compared as bytes.
    static func isWithin(_ name: String, _ domain: String) -> Bool {
        let name = Array(name.utf8)
        let domain = Array(domain.utf8)
        return name == domain || name.count > domain.count && name.suffix(domain.count).elementsEqual(domain)
            && name[name.count - domain.count - 1] == UInt8(ascii: ".")
    }

    /// The number in the key of the service at `place` in the generated file.
    static func keyNumber(_ file: RandomFile, _ place: Int) -> String {
        guard case let .object(members) = file.services[place],
              let key = members.first(where: { $0.0 == "key" }), case let .string(text) = key.1
        else { return "?" }
        return String(text.dropFirst("service-".count))
    }

    @Test func `the lookup equals the reference on every host, and shuffling the services changes nothing`() throws {
        let run = KnowledgeFuzzRun(defaultCount: Self.defaultCount)
        let suffixes = FixtureSuffixes.list
        var problems: [String] = []
        var outcomes: [String: Int] = [:]
        for index in 0 ..< run.count {
            let seed = run.firstSeed &+ UInt64(index)
            let file = RandomFile(seed: seed)
            let knowledge: DestinationKnowledgeBase
            let shuffled: DestinationKnowledgeBase
            do {
                knowledge = try KnowledgeFile.read(KnowledgeFile.file(services: .array(file.services)))
                shuffled = try KnowledgeFile.read(KnowledgeFile.file(services: .array(file.shuffled(seed: seed))))
            } catch {
                problems.append("seed \(seed): the generated file was refused, \(error)")
                continue
            }
            for text in file.hosts(seed: seed, count: Self.hostsPerFile) {
                let expected = Self.reference(text, file: file, suffixes: suffixes)
                let lookup = Self.answer(knowledge.lookUp(ObservedString(text)))
                let other = Self.answer(shuffled.lookUp(ObservedString(text)))
                outcomes[Self.kind(of: lookup), default: 0] += 1
                if lookup != expected || other != expected, problems.count < 5 {
                    problems.append("seed \(seed), host bytes \(Array(text.utf8)): \(lookup); shuffled \(other); "
                        + "reference \(expected)")
                }
            }
        }
        print("Lookup against the reference: \(run.count) files from seed \(run.firstSeed); outcomes "
            + outcomes.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", "))

        #expect(problems.isEmpty, "\(problems)")
        if run.isFull(defaultCount: Self.defaultCount) {
            let total = run.count * Self.hostsPerFile
            #expect(outcomes["named", default: 0] > total / 3, "too few hosts were named")
            #expect(outcomes["named through a shared domain", default: 0] > total / 100, "too few shared matches")
            #expect(outcomes["not recognized", default: 0] > total / 10, "too few hosts were not recognized")
            #expect(outcomes["not a host name", default: 0] > total / 20, "too few texts were no name")
        }
    }

    @Test func `a shared match and a nested match are both reached by the generated files`() {
        var shared = 0
        var nested = 0
        for seed in UInt64(0) ..< 200 {
            let file = RandomFile(seed: seed)
            shared += file.listed.count(where: \.isShared)
            nested += file.listed.count { outer in
                file.listed.contains { $0.service != outer.service && $0.domain.hasSuffix("." + outer.domain) }
            }
        }

        #expect(shared > 50)
        #expect(nested > 50)
    }
}
