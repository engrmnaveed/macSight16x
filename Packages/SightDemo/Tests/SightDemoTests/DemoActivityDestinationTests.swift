// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightDemo
import SightExplain
import SightNet
import SightPolicy
import Testing

/// Where each connection of the sample day went, as the demo's knowledge base names it: a fixture file read through
/// the real reader (`DestinationKnowledgeBase.init(decoding:suffixes:)`) with the suffix list the caller passes in.
struct DemoActivityDestinationTests {
    @Test func `the demo's knowledge base is read through the real reader, with every domain checked`() throws {
        let base = try Activity.make().knowledgeBase
        #expect(base.suffixCheck == .checked)
        #expect(base.services.map(\.name.untrusted) == [
            "Anthropic", "GitHub", "npm", "PyPI", "Toolchain telemetry", "Gmail", "Telegram",
        ])
    }

    /// The services the demo states, and whose each is, are sample data stated as fact on screen, so each is pinned
    /// here as written.
    @Test func `the demo's knowledge base names each service and its owner as written`() throws {
        let base = try Activity.make().knowledgeBase
        let named = base.services.map { [$0.name.untrusted, $0.owner.untrusted] }
        #expect(named == [
            ["Anthropic", "Anthropic"],
            ["GitHub", "GitHub"],
            ["npm", "GitHub"],
            ["PyPI", "Python Software Foundation"],
            ["Toolchain telemetry", "Example Toolchain"],
            ["Gmail", "Google"],
            ["Telegram", "Telegram"],
        ])
    }

    /// Every named service of the scenario is the knowledge base's, under the same name, but those the knowledge base
    /// cannot know: the person's own service (M2-22), a service on this Mac, which is read from the address, and the
    /// services the guide counts but does not name, which read as their hosts, each the name the scenario gives it.
    /// Where a browser connected is not kept, and nothing is named for it.
    @Test func `each connection goes where the scenario says, as the knowledge base names it`() throws {
        let activity = try Activity.make()
        for record in Activity.records(activity.inputs(through: Day.now)) {
            let expected = try #require(Day.scenario.destination(of: record.id))
            switch (expected.category, record.destination.naming) {
            case let (.unnamed, .host(host)):
                #expect(host.host.untrusted == expected.service)
                #expect(record.destination.category == nil)
                #expect(!record.destination.ownerKnown)
            case (.unrecognized, .host), (.yourOwnService, .host):
                #expect(record.destination.category == nil)
                #expect(!record.destination.ownerKnown)
            case (.notKept, .notKept):
                #expect(record.destination == .ofBrowser)
            case let (.thisMacOnly, .thisMac(name, port)):
                #expect(name == nil)
                #expect(port == .known(5432))
            case let (_, .service(key, name, host)):
                let service = try #require(activity.knowledgeBase.services.first { $0.key.rawValue == key.rawValue })
                #expect(service.name.untrusted == expected.service)
                #expect(name == ServiceName(service: service))
                #expect(host.knownValue != nil)
                #expect(record.destination.category?.rawValue == service.category.rawValue)
                #expect(record.destination.ownerKnown)
            default:
                Issue.record("a connection to \(expected.service ?? "an unrecognized host") reads otherwise")
            }
            #expect(record.destination.claim == nil)
        }
    }

    /// The hosts of copy guide §8's services table, and the first and last of the services it counts but does not
    /// name, as the knowledge base resolves them.
    @Test(arguments: [
        ("api.anthropic.com", "anthropic"),
        ("github.com", "github"),
        ("api.github.com", "github"),
        ("objects.githubusercontent.com", "github"),
        ("registry.npmjs.org", "npm"),
        ("pypi.org", "pypi"),
        ("files.pythonhosted.org", "pypi"),
        ("telemetry.toolchain.example", "toolchain-telemetry"),
        ("imap.gmail.com", "gmail"),
        ("api.telegram.org", "telegram"),
        ("cdn.static-assets.example", nil),
        ("symbols.debug-store.example", nil),
        ("staging.acme-api.example", nil),
        ("files.drop.example", nil),
    ] as [(String, String?)])
    func `the guide's hosts resolve as its services table says`(_ host: String, _ key: String?) throws {
        let base = try Activity.make().knowledgeBase
        let name = try #require(HostName(ObservedString(host)))
        switch base.lookUp(name) {
        case let .service(match):
            #expect(match.service.key.rawValue == key)
            #expect(!match.isShared)
        case .notRecognized:
            #expect(key == nil)
        default:
            Issue.record("\(host) is neither a service nor a host the knowledge base does not recognize")
        }
    }

    /// Decision 27(d) and copy guide §8: a host of the sample day that the demo's knowledge base does not list is under
    /// a name reserved for examples (RFC 2606), so no real service is implied; and the table of sample hosts covers
    /// every number the day uses, so `sampleHost` never falls back.
    @Test func `every unlisted host is under a reserved example name, and every sample host is in the table`() throws {
        let base = try Activity.make().knowledgeBase
        let reserved = [".example", ".test", ".invalid", ".localhost", "example.com", "example.net", "example.org"]
        for host in Set(SampleDay.traffic.compactMap(\.host)) {
            let name = try #require(HostName(ObservedString(host)))
            guard case .notRecognized = base.lookUp(name) else { continue }
            #expect(reserved.contains { host.hasSuffix($0) }, "\(host)")
        }
        let numbers = SampleDay.traffic.compactMap { row -> Int? in
            guard case let .sample(number) = row.service else { return nil }
            return number
        }
        #expect(Set(numbers) == Set(1 ... SampleDay.sampleHosts.count))
        for number in numbers {
            #expect(SampleDay.sampleHost(number).host == SampleDay.sampleHosts[number - 1])
        }
    }

    /// A list that could not be read checks no domain: the file is read, and every match is shared, so no service is
    /// stated as where a connection went (destinations.md §6.5).
    @Test func `with a suffix list that was not read, every recognized host reads as its host`() throws {
        let activity = try Activity.make(suffixes: .notRead)
        #expect(activity.knowledgeBase.suffixCheck != .checked)
        for record in Activity.records(activity.inputs(through: Day.now)) {
            if case .service = record.destination.naming {
                Issue.record("a service is named though no domain was checked")
            }
        }
    }
}
