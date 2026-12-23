// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import SightPolicy
import Testing

/// The step "Add to scope…" opens: it says exactly what the entry would be for, and in whose scope.
struct HoldScopeStepTests {
    static let service = "Example Code Host, with every address of its own,"
    static let inbound = Observed<Direction>.known(.inbound)

    /// Every kind of place, for one agent in one project.
    static let places: [(place: FlowDestination, added: String)] = [
        (HeldPlaces.drop, "files.drop.example"),
        (HeldPlaces.service, service),
        // An entry for a service covers no address that many share, so the host stands for itself.
        (HeldPlaces.shared, "someone.pages.code-host.example"),
        (HeldPlaces.bareAddress, "203.0.113.9"),
        (HeldPlaces.claimed, "203.0.113.9"),
        (HeldPlaces.thisMac(), "port 5432 on this Mac"),
        (HeldPlaces.host("files.drop.example", inbound), "connections from files.drop.example"),
        (HeldPlaces.host("api.code.example", inbound), "connections from \(service)"),
        (HeldPlaces.thisMac(5432, inbound), "connections from this Mac"),
    ]

    @Test(arguments: places.indices)
    func `the step names what would be added`(_ index: Int) throws {
        let row = Self.places[index]
        let step = try #require(HoldWords.text(.agent(), to: row.place).scopeStep)
        #expect(step.sentence.text == "Adds \(row.added) to Claude Code's scope for acme-api.")
    }

    /// Every kind of actor that can have a scope, for one place.
    static func scopes() throws -> [(who: HeldActor, words: String)] {
        try [
            (
                .agent(named: .unknown(.notReported)),
                "Adds files.drop.example to Claude Code's scope for this project."
            ),
            // The policy does not know the project, whatever name was seen: the entry joins the default scope.
            (
                .agent(policy: .unknown(.notReported)),
                "Adds files.drop.example to Claude Code's scope, for every project without a scope of its own."
            ),
            (.agent(rootRunning: .known(false)), "Adds files.drop.example to Claude Code's scope for acme-api."),
            (.app(), "Adds files.drop.example to Zoom's scope."),
            // A name that may not stand before "'s" is not put there.
            (.app("Zoom (beta)"), "Adds files.drop.example to its scope."),
            (.system(), "Adds files.drop.example to its scope."),
            (
                .app("Safari", isBrowser: true),
                "Adds files.drop.example to Safari's scope. Sight keeps it there as your rule until you remove it."
            ),
        ]
    }

    @Test func `the step says whose scope, and for which of its projects`() throws {
        for (who, words) in try Self.scopes() {
            let step = try #require(HoldWords.text(who).scopeStep, "\(words)")
            #expect(step.sentence.text == words)
        }
    }

    /// No answer reaches wider than its destination (policy-engine §6), so none names another host than the one shown.
    /// A long one is cut the same way in the Where row and in the step, and the details have it whole.
    @Test(arguments: [
        "files.drop.example", (1 ... 14).map { "part-\($0)" }.joined(separator: ".") + ".drop.example",
    ])
    func `an answer that lasts is for the host shown, however long its name`(_ host: String) throws {
        var words = try HoldWords(.agent())
        words.hold(HeldPlaces.host(host))
        let text = try words.text()
        let shown = text.place.name.text
        #expect(shown == host || shown.hasPrefix("…") && text.details.host?.lines.map(\.text.text) == [host])
        #expect(text.consequence(.allowForSession) == "Allowed until Claude Code stops working in acme-api.")
        #expect(text.scopeStep?.sentence.text == "Adds \(shown) to Claude Code's scope for acme-api.")

        let compiler = try HoldWords.compiler()
        let prompt = try #require(words.queue.prompt)
        for choice in [HoldChoice.allowForSession, .addToScope] {
            let change = prompt.change(
                for: choice, at: HoldWords.start.wall, with: compiler, startingFrom: .codingAgent
            ) { UUID() }
            var named: HostName?
            if case let .grant(grant)? = change, case let .host(name) = grant.destination {
                named = name.host
            } else if case let .addition(addition)? = change, case let .host(name) = addition.entry.target {
                named = name.host
            }
            #expect(named?.untrusted == host, "\(choice)")
        }
    }

    /// The words are held to the change itself: the entry the answer adds is for what the step names, in the scope it
    /// names.
    @Test func `the step's words and the entry it adds are one`() throws {
        let compiler = try HoldWords.compiler()
        for (place, added) in Self.places {
            var words = try HoldWords(.agent())
            words.hold(place)
            let prompt = try #require(words.queue.prompt)
            let change = prompt.change(
                for: .addToScope, at: HoldWords.start.wall, with: compiler, startingFrom: .codingAgent
            ) { UUID() }
            guard case let .addition(addition)? = change else {
                Issue.record("no addition for \(added)")
                continue
            }
            // What the step gives an answer to carry is what it names.
            #expect(try words.text().scopeStep?.target == prompt.reach(of: .addToScope, with: compiler), "\(added)")
            #expect(addition.owner == prompt.owner)
            #expect(addition.project == HeldActor.project)
            #expect((addition.entry.direction == .inbound) == added.hasPrefix("connections from "))
            let named: String? = switch addition.entry.target {
            case let .service(key): key.rawValue == "example-code-host" ? Self.service : nil
            case let .host(name): name.host.untrusted
            case let .address(address): address == .ipv4(127, 0, 0, 1) ? "this Mac" : address.sentenceText
            case .category, .domain, .range, .anywhere, .ownModelProvider, .connectedServices: nil
            }
            #expect(try added.hasSuffix(#require(named)), "\(added)")
            let port = addition.entry.ports.map { _ in "port 5432 on " }
            #expect(added.hasPrefix("port ") == (port != nil), "\(added)")
        }
    }
}
