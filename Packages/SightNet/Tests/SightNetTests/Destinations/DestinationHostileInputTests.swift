// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightNet
import Testing

/// Hostile knowledge base files: cut at every byte, mutated at random, with keys repeated, counts past their limits,
/// nesting deep, text that is not UTF-8, and look-alike, non-ASCII, suffix, one-label and address text where domains
/// go. The reader never traps or hangs, and whatever it reads holds every rule of the schema, checked again here by
/// rules written apart from the reader's.
///
/// Each input is made from its own seed, the first seed plus its place in the run, so a failure names the one seed
/// that makes it. `SIGHT_FUZZ_SEED` sets the first seed and `SIGHT_FUZZ_COUNT` the number of inputs; to repeat one,
/// set the seed a failure names and a count of 1.
@Suite("Knowledge base files against hostile input")
struct DestinationHostileInputTests {
    static let defaultCount = 6000

    /// How much processor time reading one input may take in a debug build before the test calls it slow. It bounds
    /// processor time, not the wall clock: a busy machine makes a read wait, and waiting is not the reader's cost
    /// (M0-23). An input over it is read again, twice, before it counts.
    static let budget = Duration.milliseconds(500)

    /// A valid file with services of every shape: nested across services, shared domains, an own domain beneath its
    /// shared domain, a name past ASCII.
    static let validFile = KnowledgeFile.file(sequence: 7, services: .array(validServices))

    static let validServices: [FixtureJSON] = [
        KnowledgeFile.service(
            key: "example-code-host",
            domains: ["code.example", "codeusercontent.example", "www.site.pages.example"],
            sharedDomains: ["site.pages.example"]
        ),
        KnowledgeFile.service(
            key: "example-cloud",
            name: "Exämple Cloud \u{1F600}",
            category: "content-delivery",
            domains: ["cloud.example"]
        ),
        KnowledgeFile.service(
            key: "example-models",
            category: "model-providers",
            domains: ["models.cloud.example"],
            sources: ["https://models.cloud.example/docs", "https://cloud.example/legal"]
        ),
    ]

    /// Text that must never be read as a service's own domain: look-alikes, Unicode, public suffixes, a name with one
    /// beneath it, one label, more than 16, addresses. A private suffix and a name with a suffix beneath it may be
    /// shared.
    static let notDomains = [
        "a.b.c.d.e.f.g.h.i.j.k.l.m.n.o.code.example", String(repeating: "a.", count: 125) + "x.y",
        "c\u{043E}de.example", "code\u{FF0E}example", "code\u{3002}example", "\u{212A}.example", "\u{0131}.example",
        "xn--cde-tdd.example", "co.example", "pages.example", "x.wild.example", "wild.example", "example", "test",
        "192.0.2.7", "[2001:db8::1]", "code.example:443", "code.example.", "*.code.example", "CODE.example",
        "code.local", "code.alt", "a.b.arpa", "code..example", "-code.example", "",
    ]

    /// Bytes JSON is made of, and a few it is not, to draw from.
    static let alphabet = Array("{}[]\":,\\ \t\n0123456789-+.eEtrufalsn\"\"\"uABCDEFabcdef/VERIFY".utf8)
        + [0x00, 0x1F, 0x7F, 0x80, 0xBF, 0xC3, 0xA9, 0xED, 0xA0, 0xF0, 0x9F, 0xFF, 0xEF, 0xBB]

    enum Mutation: CaseIterable {
        case changeBytes
        case cut
        case repeatKey
        case invalidUTF8
        case repeatServices
        case manySources
        case manyDomains
        case deep
        case domainText
        case sharedText
    }

    /// One hostile input from its seed.
    static func input(seed: UInt64) -> (kind: String, bytes: [UInt8]) {
        var random = KnowledgeRandom(state: seed)
        let mutation = Mutation.allCases[random.below(Mutation.allCases.count)]
        let bytes = changed(validFile.bytes, by: mutation, using: &random)
            ?? KnowledgeFile.file(services: .array(services(for: mutation, using: &random))).bytes
        return ("\(mutation)", bytes)
    }

    /// The valid file's bytes changed, cut, with a key repeated or with bytes that are not UTF-8; or `nil` for a
    /// mutation that makes a file of its own.
    static func changed(_ bytes: [UInt8], by mutation: Mutation, using random: inout KnowledgeRandom) -> [UInt8]? {
        var bytes = bytes
        switch mutation {
        case .changeBytes:
            for _ in 0 ..< 1 + random.below(6) {
                let index = random.below(bytes.count)
                switch random.below(3) {
                case 0: bytes[index] = random.pick(alphabet)
                case 1: bytes.remove(at: index)
                default: bytes.insert(random.pick(alphabet), at: index)
                }
            }
        case .cut:
            bytes.removeSubrange(random.below(bytes.count)...)
        case .repeatKey:
            let key = random.pick(["\"key\":", "\"domains\":", "\"schema\":", "\"kind\":", "\"sharedDomains\":"])
            let text = String(bytes: bytes, encoding: .utf8) ?? ""
            bytes = Array(text.replacingOccurrences(of: key, with: key + "[],\(key)").utf8)
        case .invalidUTF8:
            let sequences: [[UInt8]] = [[0xC0, 0xAF], [0xED, 0xA0, 0x80], [0xF4, 0x90, 0x80, 0x80], [0xFF], [0x80]]
            bytes.insert(contentsOf: random.pick(sequences), at: random.below(bytes.count))
        default:
            return nil
        }
        return bytes
    }

    /// The services of a file made for a mutation: the valid file's services repeated, a service with counts at and
    /// past its limits, nesting where a list of domains goes, or text that is no domain where one goes.
    static func services(for mutation: Mutation, using random: inout KnowledgeRandom) -> [FixtureJSON] {
        switch mutation {
        case .repeatServices:
            // Up to 60 times over: their keys, names and domains repeat.
            return [[FixtureJSON]](repeating: validServices, count: 1 + random.below(60)).flatMap(\.self)
        case .manySources:
            let count = DestinationLimits.sources - 1 + random.below(4)
            return [KnowledgeFile.service(sources: .array((0 ..< count).map { .string("https://code.example/\($0)") }))]
        case .manyDomains:
            let count = DestinationLimits.domains - 1 + random.below(4)
            let shared = DestinationLimits.sharedDomains - 1 + random.below(4)
            return [KnowledgeFile.service(
                domains: .array((0 ..< count).map { .string("d\($0).code.example") }),
                sharedDomains: .array((0 ..< shared).map { .string("s\($0).pages.example") })
            )]
        case .deep:
            let depth = 1 + random.below(40)
            return [KnowledgeFile.service(
                domains: .raw(String(repeating: "[", count: depth) + String(repeating: "]", count: depth))
            )]
        case .sharedText:
            return [KnowledgeFile.service(sharedDomains: [.string(random.pick(notDomains))])]
        default:
            return [KnowledgeFile.service(domains: ["fine.example", .string(random.pick(notDomains))])]
        }
    }

    /// What reading one input gave: "read" or the refusal's name; the rule what was read breaks, if any; and how long
    /// it took.
    struct Read {
        var outcome = ""
        var broken: String?
        var took: Duration = .zero
    }

    /// Reads bytes against the fixture list.
    static func read(_ bytes: [UInt8]) -> Read {
        var read = Read()
        read.took = processorTime {
            do {
                let knowledge = try DestinationKnowledgeBase(decoding: bytes, suffixes: FixtureSuffixes.list)
                read.broken = brokenRule(knowledge)
                read.outcome = read.broken == nil ? "read" : "read, breaking a rule"
            } catch {
                read.outcome = "\(error)"
            }
        }
        return read
    }

    @Test func `the file the mutations work on is read`() throws {
        let knowledge = try KnowledgeFile.read(Self.validFile)

        #expect(knowledge.services.count == 3)
        #expect(Self.brokenRule(knowledge) == nil)
    }

    @Test func `seeded hostile files are read or refused, never trapped, and what reads holds every rule`() {
        let run = KnowledgeFuzzRun(defaultCount: Self.defaultCount)
        var outcomes: [String: Int] = [:]
        var problems: [String] = []
        var slowest: Duration = .zero
        for index in 0 ..< run.count {
            let seed = run.firstSeed &+ UInt64(index)
            let input = Self.input(seed: seed)
            var read = Self.read(input.bytes)
            // The budget is the reader's, not the machine's: a read that looks slow is read twice more, and only an
            // input that is slow each time counts. A crowded machine can still slow one read's processor time a
            // little (a shared cache, a slower core); a reader that is slow on an input is slow on it every time.
            for _ in 0 ..< 2 where read.took > Self.budget {
                read = Self.read(input.bytes)
            }
            slowest = max(slowest, read.took)
            if let broken = read.broken, problems.count < 5 {
                problems.append("seed \(seed) (\(input.kind)): read, but \(broken)")
            }
            if read.took > Self.budget, problems.count < 5 {
                problems.append("seed \(seed) (\(input.kind)): took \(read.took)")
            }
            outcomes[read.outcome, default: 0] += 1
        }
        print("Hostile knowledge base files: \(run.count) from seed \(run.firstSeed), slowest \(slowest); "
            + outcomes.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", "))

        #expect(problems.isEmpty, "\(problems)")
        if run.isFull(defaultCount: Self.defaultCount) {
            #expect(outcomes["read", default: 0] > run.count / 50, "too few inputs read")
            for refusal: DestinationRefusal in [
                .notJSON,
                .notUTF8,
                .duplicateKey,
                .repeatedKey,
                .badSourceCount,
                .badDomainCount,
                .badDomain,
                .domainHasTooManyLabels,
                .publicSuffix,
                .publicSuffixBeneath,
                .sharedICANNSuffix,
                .reservedLabel,
                .specialUseName,
                .wrongType,
            ] {
                #expect(outcomes["\(refusal)", default: 0] > 0, "no input was refused as \(refusal)")
            }
        }
    }

    @Test func `the valid file cut at every byte is refused each time, never trapped`() {
        let bytes = Self.validFile.bytes
        var outcomes: [String: Int] = [:]
        for length in 0 ..< bytes.count {
            let refusal = KnowledgeFile.refusal(Array(bytes[..<length]))
            outcomes[refusal.map { "\($0)" } ?? "read", default: 0] += 1
        }

        #expect(outcomes["read"] == nil, "\(outcomes)")
        #expect(outcomes.values.reduce(0, +) == bytes.count)
    }

    @Test func `every byte of the valid file, changed to each of a few others, is read or refused, never trapped`() {
        let bytes = Self.validFile.bytes
        var read = 0
        for index in bytes.indices {
            for replacement: UInt8 in [0x00, 0x22, 0x2E, 0x5C, 0x7D, 0x80, 0xFF] where replacement != bytes[index] {
                var changed = bytes
                changed[index] = replacement
                if let knowledge = try? DestinationKnowledgeBase(decoding: changed, suffixes: FixtureSuffixes.list) {
                    read += 1
                    #expect(Self.brokenRule(knowledge) == nil, "byte \(index) as \(replacement)")
                }
            }
        }

        #expect(read > 0)
    }
}

/// The rules every file the reader reads must hold, written here apart from the reader's own.
extension DestinationHostileInputTests {
    /// What every file the reader reads must hold, checked by rules written here, apart from the reader's own; the
    /// first broken, or `nil`.
    static func brokenRule(_ knowledge: DestinationKnowledgeBase) -> String? {
        guard knowledge.sequence >= 1, knowledge.services.count <= DestinationLimits.services else { return "counts" }
        var all: Set<[UInt8]> = []
        var keys: Set<[UInt8]> = []
        for service in knowledge.services {
            guard keys.insert(Array(service.key.rawValue.utf8)).inserted else { return "a repeated key" }
            guard (1 ... 32).contains(service.domains.count), service.sharedDomains.count <= 8 else { return "a count" }
            let own = service.domains.map(\.untrustedBytes)
            let shared = service.sharedDomains.map(\.untrustedBytes)
            for (name, isOwn) in own.map({ ($0, true) }) + shared.map({ ($0, false) }) {
                guard all.insert(name).inserted else { return "a repeated domain" }
                // Within one service, only an own domain may sit under another, and only under a shared one.
                if let broken = brokenRule(name, among: isOwn ? own : own + shared) {
                    return broken
                }
            }
            for domain in service.domains
                where FixtureSuffixes.list.registrableDomain(of: domain, in: .icannAndPrivate) == .none
            {
                return "a public suffix"
            }
            for domain in service.domains where suffixBeneath.contains(domain.untrustedBytes) {
                return "a public suffix beneath a domain"
            }
            for domain in service.sharedDomains
                where FixtureSuffixes.list.registrableDomain(of: domain, in: .icann) == .none
            {
                return "an ICANN suffix shared"
            }
        }
        return nil
    }

    /// The names of the fixture list with a public suffix beneath them, worked out here from its rules' text: every
    /// name a plain rule or an exception is under, and a wildcard's base and every name above it.
    static let suffixBeneath: Set<[UInt8]> = {
        var names: Set<[UInt8]> = []
        for rule in FixtureSuffixes.icann + FixtureSuffixes.privateRules {
            // The leftmost label goes in every case: a wildcard's `*`, an exception's `!` and its label, or a plain
            // rule's own first label. What is left, and every name above it, has the rule beneath it.
            var labels = rule.split(separator: ".").map(String.init).dropFirst()
            while !labels.isEmpty {
                names.insert(Array(labels.joined(separator: ".").utf8))
                labels.removeFirst()
            }
        }
        return names
    }()

    /// The first rule one domain breaks, among the domains of its service it may not sit under, or `nil`.
    static func brokenRule(_ name: [UInt8], among names: [[UInt8]]) -> String? {
        guard !name.isEmpty, name.count <= 253, name.allSatisfy(isWrittenByte) else { return "a byte" }
        let labels = name.split(separator: UInt8(ascii: "."), omittingEmptySubsequences: false)
        guard labels.count >= 2 else { return "one label" }
        guard labels.count <= 16 else { return "more than 16 labels" }
        for label in labels {
            guard (1 ... 63).contains(label.count), label.first != UInt8(ascii: "-"),
                  label.last != UInt8(ascii: "-") else { return "a label" }
            guard label.count < 4 || label.dropFirst(2).prefix(2).elementsEqual(Array("--".utf8)) == false else {
                return "a reserved label"
            }
        }
        guard let last = labels.last, let first = last.first, !(0x30 ... 0x39).contains(first) else {
            return "a digit first in the last label"
        }
        let special = ["localhost", "local", "internal", "invalid", "onion", "arpa", "alt"].map { Array($0.utf8) }
        guard !special.contains(Array(last)) else { return "a special-use name" }
        for other in names where other != name && name.count > other.count {
            if name.suffix(other.count).elementsEqual(other), name[name.count - other.count - 1] == UInt8(ascii: ".") {
                return "a nested domain"
            }
        }
        return nil
    }

    static func isWrittenByte(_ byte: UInt8) -> Bool {
        (0x61 ... 0x7A).contains(byte) || (0x30 ... 0x39).contains(byte) || byte == 0x2D || byte == 0x2E
    }
}
