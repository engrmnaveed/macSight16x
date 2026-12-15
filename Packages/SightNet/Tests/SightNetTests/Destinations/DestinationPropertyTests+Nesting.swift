// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightNet
import Testing

/// The four ways one domain can sit under another of its own service, as the generated files make them
/// (destinations.md §6.1): only an own domain under a shared one is read.
extension DestinationPropertyTests {
    /// Which list the inner and the outer domain of a nesting within one service are in.
    enum NestingKind: String, CaseIterable, Sendable {
        case ownUnderShared = "an own domain under a shared one"
        case ownUnderOwn = "an own domain under an own one"
        case sharedUnderShared = "a shared domain under a shared one"
        case sharedUnderOwn = "a shared domain under an own one"

        init(innerIsShared: Bool, outerIsShared: Bool) {
            switch (innerIsShared, outerIsShared) {
            case (false, true): self = .ownUnderShared
            case (false, false): self = .ownUnderOwn
            case (true, true): self = .sharedUnderShared
            case (true, false): self = .sharedUnderOwn
            }
        }

        /// How a name would nest with each of its service's names that it is under or above, worked out as text.
        static func kinds(of name: String, isShared: Bool, among mine: [(String, Bool)]) -> [NestingKind] {
            mine.compactMap { other, otherIsShared in
                if name.hasSuffix("." + other) {
                    return NestingKind(innerIsShared: isShared, outerIsShared: otherIsShared)
                }
                if other.hasSuffix("." + name) {
                    return NestingKind(innerIsShared: otherIsShared, outerIsShared: isShared)
                }
                return nil
            }
        }
    }

    /// One service of a generated file: its key, its own domains and its shared domains.
    struct ServiceList {
        let key: String
        var domains: [String]
        var shared: [String]
    }

    /// A domain left out of a generated file because it nests within its service as the reader refuses.
    struct Nesting {
        /// The place in the file of the service it was made for.
        let service: Int
        let domain: String
        let isShared: Bool
        /// The first refused nesting it makes.
        let kind: NestingKind

        /// The same nesting, for the service at `service` in the file.
        func placed(at service: Int) -> Nesting {
            Nesting(service: service, domain: domain, isShared: isShared, kind: kind)
        }
    }

    /// The file's services with the nesting's domain added to its service, or `nil` if its list is full.
    static func services(_ file: RandomFile, adding nesting: Nesting) -> [FixtureJSON]? {
        var lists = file.lists
        if nesting.isShared {
            guard lists[nesting.service].shared.count < DestinationLimits.sharedDomains else { return nil }
            lists[nesting.service].shared.append(nesting.domain)
        } else {
            guard lists[nesting.service].domains.count < DestinationLimits.domains else { return nil }
            lists[nesting.service].domains.append(nesting.domain)
        }
        return lists.map(RandomFile.service)
    }

    @Test func `the generated files make all four nestings within a service`() {
        var counts: [NestingKind: Int] = [:]
        for seed in UInt64(0) ..< 200 {
            let file = RandomFile(seed: seed)
            for list in file.lists {
                let mine = list.domains.map { ($0, false) } + list.shared.map { ($0, true) }
                for domain in list.domains {
                    for kind in NestingKind.kinds(of: domain, isShared: false, among: mine) {
                        counts[kind, default: 0] += 1
                    }
                }
            }
            for nesting in file.refusedNestings {
                counts[nesting.kind, default: 0] += 1
            }
        }

        print("Nestings within a service in 200 generated files: "
            + NestingKind.allCases.map { "\($0.rawValue) \(counts[$0, default: 0])" }.joined(separator: ", "))
        // The listed files hold only the nesting the reader reads; the others are each made and kept apart.
        for kind in NestingKind.allCases {
            #expect(counts[kind, default: 0] > 30, "\(kind.rawValue): \(counts[kind, default: 0])")
        }
    }

    @Test func `each nesting the generator left out is refused when it is added to its file`() {
        let run = KnowledgeFuzzRun(defaultCount: Self.defaultCount)
        var problems: [String] = []
        var refused: [NestingKind: Int] = [:]
        for index in 0 ..< run.count {
            let seed = run.firstSeed &+ UInt64(index)
            let file = RandomFile(seed: seed)
            for nesting in file.refusedNestings {
                guard let services = Self.services(file, adding: nesting) else { continue }
                let refusal = KnowledgeFile.refusal(KnowledgeFile.file(services: .array(services)))
                if refusal == .nestedDomain {
                    refused[nesting.kind, default: 0] += 1
                } else if problems.count < 5 {
                    let answer = refusal.map { "\($0)" } ?? "read"
                    problems.append("seed \(seed), \(nesting.kind.rawValue) \(nesting.domain): \(answer)")
                }
            }
        }

        #expect(problems.isEmpty, "\(problems)")
        if run.isFull(defaultCount: Self.defaultCount) {
            for kind in NestingKind.allCases where kind != .ownUnderShared {
                #expect(refused[kind, default: 0] > 30, "\(kind.rawValue)")
            }
        }
    }
}
