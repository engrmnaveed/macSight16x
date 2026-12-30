// SPDX-License-Identifier: Apache-2.0

import CryptoKit
import Foundation
import SightActorsCore
import SightCore
@testable import SightDemo
import SightExplain
import SightNet
import SightPolicy
import Testing

/// The sample day's policy (`DemoPolicy`): its mode, its scopes and what each actor had reached, checked against the
/// frames, the scenario and the compiler the app uses.
struct DemoPolicyTests {
    // MARK: - The policy

    @Test func `the policy is Guard, with nothing paused, no rule and no grant`() throws {
        let policy = try SampleDayPolicy.make().admitted.policy
        #expect(policy.mode == .guard)
        #expect(policy.paused == .none)
        #expect(policy.rules.isEmpty)
        #expect(policy.grants.isEmpty)
        #expect(policy.settings == .standard)
        #expect(policy.scopes.count == 4)
    }

    /// A scope as the frames have it: whose it is, whether it is for a project, its preset and what it does with
    /// something new.
    struct Expected {
        let key: String
        var hasProject = true
        var preset = PresetKey.codingAgent
        var onNew = OnNew.scored
    }

    /// The presets are B6's, C4's and C5's, and OpenClaw's is the one its frames call a messaging bot's.
    @Test func `each session of an agent and the bot's has one scope, and no other actor has one`() throws {
        let demo = try SampleDayPolicy.make()
        let expected = [
            "Claude Code in acme-api": Expected(key: "claude-code"),
            "Claude Code in storefront-web": Expected(key: "claude-code"),
            "Codex in infra-scripts": Expected(key: "codex", onNew: .stop),
            "OpenClaw": Expected(key: "sample-openclaw", hasProject: false, preset: .assistantBot, onNew: .hold),
        ]
        for actor in Day.scenario.actors {
            let scope = try SampleDayPolicy.scope(of: actor, in: demo)
            let name = DemoScenarioTests.label(actor)
            guard let row = expected[name] else {
                #expect(scope == nil, "\(name) has a scope")
                continue
            }
            let found = try #require(scope, "\(name) has no scope")
            #expect(found.owner.agent?.rawValue == row.key)
            #expect((found.project != nil) == row.hasProject)
            #expect((actor.project != nil) == row.hasProject)
            #expect(found.preset == row.preset)
            #expect(found.onNew == row.onNew)
            #expect(found.alwaysAsk.isEmpty)
            #expect(found.never.isEmpty)
        }
        let scopes = demo.admitted.policy.scopes
        #expect(Set(scopes.map(\.id)).count == 4)
        #expect(Set(scopes.compactMap(\.project)).count == 3)
    }

    /// A scope keeps the whole of its preset's list, and what Sight learned comes after it as plain entries.
    @Test func `each scope starts with its preset's list`() throws {
        for scope in try SampleDayPolicy.make().admitted.policy.scopes {
            let preset = Preset.named(scope.preset)
            #expect(scope.mayReach.starts(with: preset.mayReach))
            #expect(scope.mayReach.count > preset.mayReach.count)
            #expect(Set(scope.mayReach).count == scope.mayReach.count, "an entry is listed twice")
        }
    }

    /// The scope editor lists the entries themselves (B15), so none may name a service its agent was never at.
    @Test func `each service a scope learned is one its agent has reached`() throws {
        let demo = try SampleDayPolicy.make()
        let history = demo.history(before: Day.now)
        for scope in demo.admitted.policy.scopes {
            let learned = scope.mayReach.dropFirst(Preset.named(scope.preset).mayReach.count)
            let reached = try #require(history.byActor[scope.owner]).map(SampleDayPolicy.entry)
            #expect(!learned.isEmpty)
            #expect(Set(learned).subtracting(reached) == [], "\(scope.owner)")
        }
    }

    /// The two agents the bundled registry lists are named by its keys, Claude Code in both its scopes. OpenClaw is not
    /// in it, so its key is the sample data's own and must stay one no registry entry has. Cursor, an app, has none.
    @Test func `an agent the registry lists has its key, and the sample key is no entry's`() throws {
        let registry = try #require(Bundled.registry)
        let keys = Set(registry.entries.map(\.key.rawValue))
        let owners = try SampleDayPolicy.make().admitted.policy.scopes.compactMap(\.owner.agent?.rawValue)
        #expect(owners.filter(keys.contains) == ["claude-code", "claude-code", "codex"])
        #expect(owners.filter { !keys.contains($0) } == ["sample-openclaw"])
    }

    /// The compiler the app uses takes the policy with the bundled registry, the demo's knowledge base and the bundled
    /// suffix list, before the day and at its end, and leaves nothing of the history out.
    @Test func `the policy compiles with the bundled registry and the demo's knowledge base`() throws {
        let demo = try SampleDayPolicy.make()
        let registryBytes = Bundled.bytes("Resources/Registry/agents.json")
        let registry = try #require(Bundled.registry)
        let compiler = try PolicyCompiler(
            registry: registry,
            registryIdentity: #require(DataIdentity(
                sequence: UInt64(registry.sequence),
                digest: Array(SHA256.hash(data: registryBytes))
            )),
            knowledgeBase: Activity.make().knowledgeBase,
            knowledgeBaseDigest: Array(SHA256.hash(data: SampleDay.knowledgeBaseFile))
        )
        for moment in [Day.scenario.dayStart, Day.now] {
            let table = try compiler.compile(demo.admitted, generation: 1, history: demo.history(before: moment))
            #expect(table.header.mode == .guard)
            #expect(!table.header.suffixListNotKnown)
            #expect(!table.header.knownShed)
            #expect(!table.header.usualUploadsShed)
            #expect(table.count(.scopes) >= 4)
        }
    }

    /// Neither changes what was decided. With no suffix list the demo's services read as their hosts, as everywhere in
    /// the demo, so a learned entry then names a host where it would have named a service.
    @Test func `the policy is made with no registry and with a suffix list that was not read`() throws {
        let demo = try SampleDayPolicy.make()
        let unnamed = try SampleDayPolicy.make(Activity.make(registry: nil))
        #expect(unnamed.admitted == demo.admitted)
        let unread = try SampleDayPolicy.make(Activity.make(suffixes: .notRead))
        #expect(unread.admitted.policy.scopes.map(\.id) == demo.admitted.policy.scopes.map(\.id))
        for connection in Day.scenario.connections {
            let decision = demo.decision(of: connection.id, through: Day.now)
            #expect(unnamed.decision(of: connection.id, through: Day.now) == decision)
            #expect(unread.decision(of: connection.id, through: Day.now) == decision)
        }
    }

    // MARK: - The services a scope allows

    /// "11 services allowed", "9", "8" and "9": the frame's own words, in the order of its rows. The second is the
    /// frame's for Cursor, and the day's for Claude Code's session in storefront-web: of the services that Claude Code
    /// reached in either session, those its scope there allows.
    @Test func `the services each scope allows are the frame's`() throws {
        let demo = try SampleDayPolicy.make()
        let frame = String(bytes: Bundled.bytes("docs/design/handoff/B6-Agents.dc.html"), encoding: .utf8) ?? ""
        let drawn = frame.matches(of: /(\d+) services allowed/).compactMap { Int($0.output.1) }
        #expect(drawn == [11, 9, 8, 9])
        #expect(demo.admitted.policy.scopes.map { demo.servicesAllowed(by: $0, before: Day.now) } == drawn)
    }

    /// The count is of what the agent reached, so it is none for a scope whose agent has reached nothing, and it takes
    /// in neither what the scope asks about or stops nor what it does not cover.
    @Test func `what a scope asks about, stops or does not cover is not a service it allows`() throws {
        let demo = try SampleDayPolicy.make()
        let scope = try #require(demo.admitted.policy.scopes.first)
        let gitHub = try ScopeEntry(.service(ServiceKey("github")))
        let count = demo.servicesAllowed(by: scope, before: Day.now)
        for list in [\Scope.never, \Scope.alwaysAsk] {
            var narrower = scope
            narrower[keyPath: list] = [gitHub]
            #expect(demo.servicesAllowed(by: narrower, before: Day.now) == count - 1)
        }
        var empty = scope
        empty.mayReach = []
        #expect(demo.servicesAllowed(by: empty, before: Day.now) == 0)
        var anothers = scope
        anothers.owner = try .agent(key: AgentKey(rawValue: "reached-nothing"))
        #expect(demo.servicesAllowed(by: anothers, before: Day.now) == 0)
        var wide = scope
        wide.mayReach = [ScopeEntry(.anywhere)]
        // Toolchain telemetry, which it reached at 09:26, is in no list of its real scope.
        #expect(demo.servicesAllowed(by: wide, before: Day.now) == count + 1)
        #expect(demo.servicesAllowed(by: wide, before: Day.at(9, 26)) == count)
    }

    // MARK: - What was reached

    /// The services an agent reached before the sample day and not on it are services another actor reaches in the day,
    /// so the history makes nothing up; and all an agent had reached before the day is in its scope. Of Claude Code's
    /// two, that is the one for acme-api: the other session's does not list all that both have reached.
    @Test func `what an agent reached only before the day is a service of the day, in its scope`() throws {
        let demo = try SampleDayPolicy.make()
        let kept = Day.scenario.actors.map(\.name.untrusted).filter { $0 != "Safari" }
        let places = try kept.reduce(into: Set()) { try $0.formUnion(SampleDayPolicy.places(of: $1)) }
        for (name, count) in [("Claude Code", 0), ("Codex", 4), ("OpenClaw", 0)] {
            let scope = try SampleDayReview.scope(of: name, in: demo.admitted.policy)
            let known = try #require(demo.history(before: Day.scenario.dayStart).byActor[scope.owner])
            let earlier = try known.subtracting(SampleDayPolicy.places(of: name))
            #expect(earlier.count == count, "\(name)")
            #expect(earlier.isSubset(of: places), "\(name)")
            #expect(demo.servicesAllowed(by: scope, before: Day.scenario.dayStart) == known.count, "\(name)")
        }
    }

    /// The history a connection is judged with holds what was reached before it: the telemetry is new at 09:26:02 and
    /// known afterwards, and nothing else of the day is new but the held place, which was never reached.
    @Test func `the telemetry is known once it was reached, and the held place never`() throws {
        let demo = try SampleDayPolicy.make()
        let claudeCode = try ActorRef.agent(key: AgentKey(rawValue: "claude-code"))
        let telemetry = try KnownDestination.service(ServiceKey("toolchain-telemetry"))
        let held = try KnownDestination.name(#require(HostName(ObservedString("files.drop.example"))))
        let start = Day.at(9, 26, 2)
        for (moment, isKnown) in [(Day.scenario.dayStart, false), (start, false), (Day.at(9, 26, 3), true)] {
            let history = demo.history(before: moment)
            #expect(history.byActor[claudeCode]?.contains(telemetry) == isKnown)
            #expect(history.onThisMac.contains(telemetry) == isKnown)
        }
        let first = demo.history(before: Day.scenario.dayStart)
        let last = demo.history(before: .distantFuture)
        #expect(last.byActor[claudeCode] == first.byActor[claudeCode]?.union([telemetry]))
        #expect(last.onThisMac == first.onThisMac.union([telemetry]))
        for history in [first, last] {
            #expect(!history.onThisMac.contains(held))
            #expect(history.byActor.values.allSatisfy { !$0.contains(held) })
        }
    }

    /// Only the three with a scope and macOS have a history of their own, since only their connections can be scored.
    /// Another account's address is in neither history, nor is this Mac itself.
    @Test func `the history is the scored actors' and this Mac's`() throws {
        let demo = try SampleDayPolicy.make()
        let history = demo.history(before: Day.now)
        let owners = demo.admitted.policy.scopes.map(\.owner)
        #expect(Set(history.byActor.keys) == Set(owners + [.system]))
        #expect(history.byActor.values.allSatisfy { $0.isSubset(of: history.onThisMac) })
        #expect(try history.byActor[.system] == SampleDayPolicy.places(of: "macOS"))

        let kept = Day.scenario.actors.map(\.name.untrusted).filter { $0 != "Safari" }
        var expected = try kept.reduce(into: Set()) { try $0.formUnion(SampleDayPolicy.places(of: $1)) }
        try expected.remove(.name(#require(HostName(ObservedString("files.drop.example")))))
        #expect(history.onThisMac == expected)
        for place in history.onThisMac {
            if case .address = place {
                Issue.record("the history holds an address")
            }
        }
    }

    /// Where a browser connected is not kept (`../decisions.md` #98). macOS reached every place Safari did, so the
    /// day's history alone cannot show it: a history of Safari's records and nothing else is empty.
    @Test func `a browser's connections add nothing to the history`() throws {
        let safari = try #require(Day.scenario.actors.first { $0.name.untrusted == "Safari" })
        let records = try Activity.records(Activity.make().inputs(through: Day.now))
            .filter { $0.subject.id == safari.id }
        #expect(!records.isEmpty)
        let reached = DemoReached(records: records, owners: [safari.id: .system], earlier: [:])
        #expect(reached.history(before: .distantFuture, usualUpload: [:]) == .none)
    }

    /// The guide says the held upload is "more than this agent usually sends to a new service" (§8), so its usual is
    /// known and less than a fifth of it, and the telemetry's 8 KB is not five times it.
    @Test func `the usual upload makes the held upload a large one, and the telemetry's not`() throws {
        let demo = try SampleDayPolicy.make()
        let usual = demo.history(before: Day.now).usualUpload
        let claudeCode = try ActorRef.agent(key: AgentKey(rawValue: "claude-code"))
        #expect(Set(usual.keys) == [claudeCode])
        let bytes = try #require(usual[claudeCode])
        #expect(bytes * 5 < 1_200_000)
        #expect(bytes * 5 >= 8000)
    }
}
