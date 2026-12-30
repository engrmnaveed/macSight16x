// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightExplain
import Testing

/// Where an agent works and what it runs inside, as its row and its page say it (M2-41): "acme-api · Inside Terminal".
/// What a name may hold is `AgentsNameRuleTests`' and `AgentsNameRulePropertyTests`' in the slot of the host.
struct AgentPlaceSentenceTests {
    static func reading(
        _ host: AgentRun.Host,
        project: AgentRun.Project = .named(ObservedString("acme-api"), parent: nil),
        _ kind: SentenceReading.Kind = .styled
    ) throws -> SentenceReading {
        let run = try Agents.run(Subjects.registered("Claude Code"), project: project, host: host)
        return Sentence.agentPlace(run, context: AgentsWords.context).reading(kind)
    }

    @Test func `an agent's place is its project and the app it runs inside, as the guide has it`() throws {
        let styled = try Self.reading(.app(ObservedString("Terminal")))
        #expect(try styled.text == CopyGuide.pattern("Where an agent runs"))
        #expect(styled.names.map { String(styled.text[$0.range]) } == ["acme-api", "Terminal"])
        #expect(styled.names.map(\.slot) == [.project, .tool])
        #expect(styled.names.map(\.origin) == [.observed, .observed])
        let plain = try Self.reading(.app(ObservedString("Example Editor")), .plain)
        #expect(plain.text == "\u{201C}acme-api\u{201D} \u{B7} Inside \u{201C}Example Editor\u{201D}")
        #expect(try Self.reading(.program(ObservedString("tmux"))).text == "acme-api \u{B7} Inside tmux")
    }

    @Test(arguments: [
        AgentRun.Host.none, .notKnown, .app(ObservedString("")), .app(ObservedString("\u{200B}\u{202E}")),
        .program(ObservedString(" ")),
    ])
    func `with no host to name, the place is the project alone`(host: AgentRun.Host) throws {
        for kind in SentenceReading.Kind.allCases {
            let run = try Agents.run(Subjects.registered("Claude Code"), host: host)
            let project = Sentence.agentProject(run, context: AgentsWords.context).reading(kind)
            #expect(try Self.reading(host, kind) == project)
        }
    }

    @Test func `the host is said beside whatever is known of the project`() throws {
        let host = AgentRun.Host.app(ObservedString("Terminal"))
        let work = AgentRun.Project.named(ObservedString("acme-api"), parent: .named(ObservedString("work")))
        #expect(try Self.reading(host, project: work).text == "acme-api in work \u{B7} Inside Terminal")
        #expect(try Self.reading(host, project: .none).text == "No project \u{B7} Inside Terminal")
        #expect(try Self.reading(host, project: .notKnown).text == "Project not known \u{B7} Inside Terminal")
    }

    /// Anybody can give a folder an app's name, so one that reads as an app Sight knows is said as a program of that
    /// name, as everywhere else.
    @Test(arguments: ["Cursor", "macOS", "Claude Code"])
    func `a host named like one Sight knows is a program named so`(name: String) throws {
        for host in [AgentRun.Host.app(ObservedString(name)), .program(ObservedString(name))] {
            #expect(try Self.reading(host).text == "acme-api \u{B7} Inside a program named \(name)")
        }
    }

    /// An app that was recognized has the registry's name for it, as it has in its own row, and is not marked.
    @Test(arguments: SentenceReading.Kind.allCases)
    func `a host Sight recognized is said by its name`(_ kind: SentenceReading.Kind) throws {
        let reading = try Self.reading(.recognized(BundledRegistry.entry(named: "Cursor")), kind)
        #expect(reading.text.hasSuffix(" \u{B7} Inside Cursor"))
        #expect(reading.names.map(\.origin) == [.observed, .dataFile])
        #expect(reading.names.map(\.slot) == [.project, .tool])
    }

    @Test func `an app is a host by the name of its own row`() throws {
        let entry = try BundledRegistry.entry(named: "Cursor")
        #expect(AgentRun.Host.app(named: .registered(entry)) == .recognized(entry))
        #expect(AgentRun.Host.app(named: .observed(ObservedString("Cursor"))) == .app(ObservedString("Cursor")))
        #expect(AgentRun.Host.app(named: .unnamed) == .notKnown)
    }

    @Test func `a host's name of 300 characters is cut as every other name is`() throws {
        let shown = String(repeating: "n", count: SentenceName.maximumCharacters - 1) + "\u{2026}"
        let long = try Self.reading(.app(ObservedString(String(repeating: "n", count: 300))))
        #expect(long.text == "acme-api \u{B7} Inside \(shown)")
    }

    /// Glance and the Now view say where an agent works, and not in what.
    @Test func `the project alone says nothing of the host`() throws {
        let run = try Agents.run(Subjects.registered("Claude Code"), host: .app(ObservedString("Terminal")))
        #expect(Sentence.agentProject(run, context: AgentsWords.context).reading(.styled).text == "acme-api")
    }
}
