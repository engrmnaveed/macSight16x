// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightNet
import Testing

/// Every limit of a knowledge base file: a file at the limit is read, and one past it is refused (destinations.md
/// §6.2).
@Suite("Knowledge base limits")
struct DestinationLimitTests {
    /// A file padded with spaces after its value to exactly `size` bytes.
    static func padded(_ value: FixtureJSON, to size: Int) -> [UInt8] {
        let bytes = value.bytes
        return bytes + [UInt8](repeating: UInt8(ascii: " "), count: max(0, size - bytes.count))
    }

    @Test func `the file's limits are the plan's`() {
        #expect(DestinationLimits.fileBytes == 1_048_576)
        #expect(DestinationLimits.services == 2048)
        #expect(DestinationLimits.domainsInFile == 16384)
        #expect(DestinationLimits.domains == 32)
        #expect(DestinationLimits.sharedDomains == 8)
        #expect(DestinationLimits.sources == 4)
        #expect(DestinationLimits.sourceBytes == 256)
        #expect(DestinationLimits.keyBytes == 64)
        #expect(DestinationLimits.nameBytes == 64)
        #expect(DestinationLimits.descriptionBytes == 160)
    }

    @Test func `the strict reader is given the file's own structural limits, well inside its maximums`() {
        #expect(DestinationLimits.structure == DataFileLimits(
            fileBytes: DestinationLimits.fileBytes,
            depth: DestinationLimits.depth,
            stringBytes: DestinationLimits.stringBytes,
            numberBytes: DestinationLimits.numberBytes,
            objectMembers: DestinationLimits.objectMembers
        ))
        #expect(DestinationLimits.depth == 8)
        #expect(DestinationLimits.objectMembers == 32)
        #expect(DestinationLimits.depth <= DataFileLimits.maximumDepth)
        #expect(DestinationLimits.objectMembers <= DataFileLimits.maximumObjectMembers)
        #expect(DestinationLimits.stringBytes >= DestinationLimits.sourceBytes)
        #expect(DestinationLimits.stringBytes >= HostName.maximumBytes)
    }

    @Test func `a file of exactly 1 MiB is read, and one byte more is refused as too large before anything else`() {
        let file = KnowledgeFile.file()

        #expect(KnowledgeFile.refusal(Self.padded(file, to: DestinationLimits.fileBytes)) == nil)
        #expect(KnowledgeFile.refusal(Self.padded(file, to: DestinationLimits.fileBytes + 1)) == .tooLarge)
        // Too large wins over anything else wrong with it.
        let notJSON = [UInt8](repeating: UInt8(ascii: "x"), count: DestinationLimits.fileBytes + 1)
        #expect(KnowledgeFile.refusal(notJSON) == .tooLarge)
    }

    @Test func `a file of 2,048 services is read, and one of 2,049 is refused`() throws {
        let atLimit = KnowledgeFile.file(services: .array(KnowledgeFile.numbered(DestinationLimits.services)))
        let past = KnowledgeFile.file(services: .array(KnowledgeFile.numbered(DestinationLimits.services + 1)))

        #expect(atLimit.bytes.count <= DestinationLimits.fileBytes)
        #expect(past.bytes.count <= DestinationLimits.fileBytes)
        #expect(try KnowledgeFile.read(atLimit).services.count == DestinationLimits.services)
        #expect(KnowledgeFile.refusal(past) == .tooManyServices)
    }

    /// Services with `perService` domains each, `d<n>.s<m>.example`, and as many shared domains, for `count` domains
    /// in all.
    static func services(domains count: Int, perService: Int = 32, sharedPerService: Int = 0) -> FixtureJSON {
        var services: [FixtureJSON] = []
        var made = 0
        var place = 0
        while made < count {
            let domains = min(perService, count - made)
            made += domains
            let shared = min(sharedPerService, count - made)
            made += shared
            services.append(KnowledgeFile.service(
                key: .string("service-\(place)"),
                domains: .array((0 ..< domains).map { .string("d\($0).s\(place).example") }),
                sharedDomains: .array((0 ..< shared).map { .string("h\($0).s\(place).pages.example") })
            ))
            place += 1
        }
        return .array(services)
    }

    @Test func `a file of 16,384 domains is read, and one of one more is refused, shared domains counted`() throws {
        let atLimit = KnowledgeFile.file(services: Self.services(domains: DestinationLimits.domainsInFile))
        let past = KnowledgeFile.file(services: Self.services(domains: DestinationLimits.domainsInFile + 1))
        let sharedPast = KnowledgeFile.file(services: Self.services(
            domains: DestinationLimits.domainsInFile + 1,
            perService: 24,
            sharedPerService: 8
        ))

        #expect(past.bytes.count <= DestinationLimits.fileBytes)
        #expect(sharedPast.bytes.count <= DestinationLimits.fileBytes)
        let knowledge = try KnowledgeFile.read(atLimit)
        #expect(knowledge.services.reduce(0) { $0 + $1.domains.count } == DestinationLimits.domainsInFile)
        #expect(KnowledgeFile.refusal(past) == .tooManyDomains)
        #expect(KnowledgeFile.refusal(sharedPast) == .tooManyDomains)
    }

    @Test func `a service of 32 domains, 8 shared domains and 4 sources is read`() throws {
        let service = KnowledgeFile.service(
            domains: .array((0 ..< 32).map { .string("d\($0).code.example") }),
            sharedDomains: .array((0 ..< 8).map { .string("s\($0).pages.example") }),
            sources: .array((0 ..< 4).map { .string("https://code.example/\($0)") })
        )
        let knowledge = try KnowledgeFile.read(KnowledgeFile.with(service))

        #expect(knowledge.services.first?.domains.count == 32)
        #expect(knowledge.services.first?.sharedDomains.count == 8)
    }

    @Test func `texts at their limits are read: a key and a name of 64 bytes, a description of 160`() throws {
        let service = KnowledgeFile.service(
            key: .string(String(repeating: "k", count: 64)),
            name: .string(String(repeating: "n", count: 62) + "\u{E9}"),
            owner: .string(String(repeating: "o", count: 64)),
            description: .string(String(repeating: "d", count: 160)),
            sources: [.string("https://code.example/" + String(repeating: "a", count: 235))]
        )
        let knowledge = try KnowledgeFile.read(KnowledgeFile.with(service))

        #expect(knowledge.services.first?.key.rawValue.utf8.count == 64)
        #expect(knowledge.services.first?.name.untrusted.utf8.count == 64)
    }

    @Test func `a domain of 253 bytes and one of 16 labels are read, shared or not`() throws {
        let most = HostName.maximumListedLabels
        // 15 labels of 15 bytes, each with its dot, and a last one of 13.
        let longest = String(repeating: "abcdefghijklmno.", count: most - 1) + "abcdefghijklm"
        let short = String(repeating: "a.", count: most - 2)
        let service = KnowledgeFile.service(
            domains: [.string(longest), .string(short + "x.y")],
            sharedDomains: [.string(short + "x.z")]
        )
        let read = try #require(KnowledgeFile.read(KnowledgeFile.with(service)).services.first)

        #expect(longest.utf8.count == HostName.maximumBytes)
        #expect(read.domains.map(\.untrusted) == [longest, short + "x.y"])
        #expect((read.domains + read.sharedDomains).map(\.labelCount) == [16, 16, 16])
    }

    static let structural: [RefusalCase] = [
        RefusalCase("not JSON", .raw("schema: 1"), .notJSON),
        RefusalCase(
            "a trailing comma",
            .raw(KnowledgeFile.file().text.replacingOccurrences(of: "]}", with: "],}")),
            .notJSON
        ),
        RefusalCase("something after the value", .raw(KnowledgeFile.file().text + "{}"), .notJSON),
        RefusalCase("a byte order mark", .raw("\u{FEFF}" + KnowledgeFile.file().text), .notJSON),
        RefusalCase("a key named twice in the file", .raw("{\"schema\":1,\"schema\":1}"), .duplicateKey),
        RefusalCase(
            "a key named twice in a service",
            .raw(KnowledgeFile.file().text.replacingOccurrences(
                of: "\"owner\":",
                with: "\"owner\":\"x\",\"owner\":"
            )),
            .duplicateKey
        ),
        RefusalCase(
            "33 members in the file",
            KnowledgeFile.file().with((0 ..< 28).map { ("extra\($0)", 1) }),
            .tooManyMembers
        ),
        RefusalCase(
            "32 members in the file, read past the strict reader",
            KnowledgeFile.file().with((0 ..< 27).map { ("extra\($0)", 1) }),
            .unknownField
        ),
        RefusalCase(
            "a string of 257 bytes",
            KnowledgeFile.with(KnowledgeFile.service(description: .string(String(repeating: "d", count: 257)))),
            .textTooLong
        ),
        RefusalCase(
            "a number of 33 characters",
            KnowledgeFile.file(sequence: .number(String(repeating: "1", count: 33))),
            .textTooLong
        ),
        RefusalCase(
            "a number of 32 characters, read past the strict reader",
            KnowledgeFile.file(sequence: .number(String(repeating: "1", count: 32))),
            .badSequence
        ),
        RefusalCase(
            "a string of 256 bytes, read past the strict reader",
            KnowledgeFile.with(KnowledgeFile.service(description: .string(String(repeating: "d", count: 256)))),
            .badDisplayText
        ),
    ]

    @Test(arguments: structural)
    func `the strict reader's refusals are the knowledge base's`(_ fault: RefusalCase) {
        #expect(KnowledgeFile.refusal(fault.file) == fault.refusal, "\(fault.name)")
    }

    /// A file nested to a depth the test works out from the file itself, and the refusal it must give.
    struct DepthCase: Sendable, CustomTestStringConvertible {
        let name: String
        let file: FixtureJSON
        let depth: Int
        let refusal: DestinationRefusal

        var testDescription: String {
            name
        }
    }

    /// The limit, 8, and one past it, at the top of the file and inside a service, each row's depth worked out from its
    /// file. A schema 1 file nests four deep: the file, its list of services, a service and its list of domains. Past
    /// the strict reader, the file is refused next for a field it does not define, or for an array where a domain goes.
    static let depths: [DepthCase] = [
        DepthCase(
            name: "the file's object and 8 arrays, 9 deep",
            file: KnowledgeFile.file().with([("x", .arrays(8))]),
            depth: 9,
            refusal: .nestedTooDeep
        ),
        DepthCase(
            name: "the file's object and 7 arrays, 8 deep, read past the strict reader",
            file: KnowledgeFile.file().with([("x", .arrays(7))]),
            depth: 8,
            refusal: .unknownField
        ),
        DepthCase(
            name: "a service's domains as 6 arrays, 9 deep",
            file: KnowledgeFile.with(KnowledgeFile.service(domains: .arrays(6))),
            depth: 9,
            refusal: .nestedTooDeep
        ),
        DepthCase(
            name: "a service's domains as 5 arrays, 8 deep, read past the strict reader",
            file: KnowledgeFile.with(KnowledgeFile.service(domains: .arrays(5))),
            depth: 8,
            refusal: .wrongType
        ),
    ]

    @Test(arguments: depths)
    func `a file nested to the limit passes the strict reader, and one level more is refused`(_ fault: DepthCase) {
        #expect(fault.file.depth == fault.depth, "\(fault.name)")
        #expect(KnowledgeFile.refusal(fault.file) == fault.refusal, "\(fault.name)")
    }

    @Test func `a schema 1 file nests four deep`() {
        #expect(KnowledgeFile.file().depth == 4)
        #expect(FixtureJSON.arrays(3).depth == 3)
        #expect(FixtureJSON.arrays(3).text == "[[[]]]")
    }

    @Test func `text that is not UTF-8 is refused`() {
        var bytes = KnowledgeFile.file().bytes
        bytes.insert(contentsOf: [0xC3, 0x28], at: bytes.count - 3)

        #expect(KnowledgeFile.refusal(bytes) == .notUTF8)
    }
}
