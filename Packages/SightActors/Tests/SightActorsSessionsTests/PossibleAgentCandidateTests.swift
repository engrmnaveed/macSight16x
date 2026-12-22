// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

// Who the candidate is (docs/engineering/actors-and-agents.md §5): the program that itself made the contact, wherever
// it runs, never the terminal or the app the resolver names for it. Each world is run through the real session seam,
// so every attribution is the one the app would have.

@Suite("Who may be a possible agent")
struct PossibleAgentCandidateTests {
    /// The activity of one process of a world, gathered as a caller would: what is below it, what the seam says of it
    /// and whether the fixture registry knows it.
    static func activity(
        of key: ProcessKey,
        in driver: SeamDriver,
        contacts: [ProcessKey],
        isAnotherPersons: Bool = false
    ) throws -> ProgramActivity {
        let records = driver.world.records
        let candidate = try #require(records[key])
        func isBelow(_ record: ObservedProcess) -> Bool {
            guard case let .known(parent) = record.parent else { return false }
            return parent == key || records[parent].map(isBelow) ?? false
        }
        let below = records.values.filter(isBelow)
        return ProgramActivity(
            candidate: candidate,
            below: below,
            inAgentsSessions: Set(below.map(\.key).filter { process in
                SessionAttributionTests.session(driver.seam.attribution(of: process)) != nil
            }),
            attribution: driver.seam.attribution(of: key),
            runsProgramSince: candidate.firstSeen,
            isAnotherPersons: .known(isAnotherPersons),
            isBrowser: .known(false),
            isInRegistry: .known(EngineRegistry.matcher().recognize(candidate) != nil),
            contacts: .known(contacts.map { process in
                ModelProviderContact(
                    process: process,
                    provider: PossibleAgentFixture.provider,
                    basis: .boundName,
                    firstSeen: driver.world.time,
                    lastSeen: driver.world.time
                )
            })
        )
    }

    /// The candidate behind a contact, as the rule's callers find it.
    static func candidate(behind key: ProcessKey, in driver: SeamDriver) -> ProcessKey? {
        OwnProgram.topProcess(of: key, in: ProcessSnapshot(driver.world.records.values))?.key
    }

    /// A terminal's window: the terminal, `login` and a shell.
    static func terminal(in driver: inout SeamDriver) -> (terminal: ProcessKey, shell: ProcessKey) {
        let terminal = driver.world.start(500, .terminal)
        let login = driver.world.start(501, .platform("/usr/bin/login"), parent: terminal)
        return (terminal, driver.world.start(502, .shell, parent: login))
    }

    @Test func `an unknown command-line agent in a terminal is proposed as itself, and the terminal is not`() throws {
        var driver = SeamDriver()
        let window = Self.terminal(in: &driver)
        let agent = driver.world.start(600, .helper, parent: window.shell)
        driver.world.tick()
        driver.world.start(601, .shell, parent: agent)
        driver.run()

        // The resolver names the terminal for it, which is who runs it and not what it is.
        guard case let .answered(answer) = driver.seam.attribution(of: agent) else {
            Issue.record("no answer")
            return
        }
        #expect(answer.attribution.actor == .app(bundlePath: ObservedString("/Applications/Example Terminal.app")))

        #expect(Self.candidate(behind: agent, in: driver) == agent)
        let proposal = try PossibleAgentFixture.proposal(Self.activity(of: agent, in: driver, contacts: [agent]))
        #expect(proposal?.process == agent)
        #expect(proposal?.program == .program(path: ObservedString("/opt/example/bin/example-helper")))

        for above in [window.terminal, window.shell] {
            let activity = try Self.activity(of: above, in: driver, contacts: [agent])
            #expect(PossibleAgentFixture.proposal(activity) == nil)
        }
        let terminal = try Self.activity(of: window.terminal, in: driver, contacts: [agent])
        #expect(PossibleAgentRule.finding(for: terminal) == .notProposed(.noProviderSeen))
    }

    @Test func `a script in a terminal that calls a model makes neither the terminal nor its shell an agent`() throws {
        var driver = SeamDriver()
        let window = Self.terminal(in: &driver)
        let script = driver.world.start(600, .node, parent: window.shell)
        let curl = driver.world.start(601, .curl, parent: window.shell)
        driver.run()
        for above in [window.terminal, window.shell] {
            let activity = try Self.activity(of: above, in: driver, contacts: [script, curl])
            #expect(PossibleAgentFixture.proposal(activity) == nil)
        }
        let activity = try Self.activity(of: script, in: driver, contacts: [script])
        #expect(PossibleAgentRule.finding(for: activity) == .notProposed(.tooFewToolsSeen))
    }

    @Test func `an app is proposed for what its helper reached and another of its helpers started`() throws {
        var driver = SeamDriver()
        let chat = driver.world.start(500, .chat)
        let network = driver.world.start(501, .chatHelper("Example Network"), parent: chat)
        let runner = driver.world.start(502, .chatHelper("Example Runner"), parent: chat)
        driver.world.start(503, .shell, parent: runner)
        driver.run()
        #expect(Self.candidate(behind: network, in: driver) == chat)
        let proposal = try PossibleAgentFixture.proposal(Self.activity(of: chat, in: driver, contacts: [network]))
        #expect(proposal?.program == .app(bundlePath: ObservedString("/Applications/Example Chat.app")))
        #expect(proposal?.tools.map(\.path.untrusted) == ["/bin/zsh"])
    }

    @Test func `a chat app with three helpers and no other program is not proposed`() throws {
        var driver = SeamDriver()
        let chat = driver.world.start(500, .chat)
        for (index, name) in ["Example One", "Example Two", "Example Three"].enumerated() {
            driver.world.start(501 + Int32(index), .chatHelper(name), parent: chat)
        }
        driver.run()
        let activity = try Self.activity(of: chat, in: driver, contacts: [chat])
        #expect(PossibleAgentRule.finding(for: activity) == .notProposed(.tooFewToolsSeen))
    }

    @Test func `a program an agent's session holds is that agent's, and so is the agent`() throws {
        var driver = SeamDriver()
        let window = Self.terminal(in: &driver)
        let agent = driver.world.start(600, .agent, parent: window.shell)
        let helper = driver.world.start(601, .helper, parent: agent)
        driver.world.start(602, .shell, parent: helper)
        driver.run()
        for process in [agent, helper] {
            let activity = try Self.activity(of: process, in: driver, contacts: [process])
            #expect(PossibleAgentRule.finding(for: activity) == .notProposed(.inASession))
        }
    }

    @Test func `an app that brings a known agent with it is not proposed for what that agent does`() throws {
        var driver = SeamDriver()
        let chat = driver.world.start(500, .chat)
        let bundled = EngineProgram.signed(
            "/Applications/Example Chat.app/Contents/Resources/bin/example-agent", "com.example.agent",
            team: "EXAMPLETM1"
        )
        let agent = driver.world.start(501, bundled, parent: chat)
        // A helper of the app's that the agent started: in the agent's session too.
        let helper = driver.world.start(502, .chatHelper("Example Network"), parent: agent)
        driver.world.start(503, .shell, parent: agent)
        driver.world.start(504, .shell, parent: chat)
        driver.run()
        let activity = try Self.activity(of: chat, in: driver, contacts: [agent, helper])
        #expect(activity.inAgentsSessions.isSuperset(of: [agent, helper]))
        #expect(PossibleAgentRule.finding(for: activity) == .notProposed(.noProviderSeen))

        // With a contact of its own, it is proposed for its own work alone.
        let own = try PossibleAgentFixture.proposal(Self.activity(of: chat, in: driver, contacts: [chat]))
        #expect(own?.tools.map(\.path.untrusted) == [
            "/Applications/Example Chat.app/Contents/Resources/bin/example-agent", "/bin/zsh",
        ])
    }

    @Test func `a program of another person's login is never judged`() throws {
        var driver = SeamDriver()
        let helper = driver.world.start(600, .helper)
        driver.world.start(601, .shell, parent: helper)
        driver.run()
        let activity = try Self.activity(of: helper, in: driver, contacts: [helper], isAnotherPersons: true)
        #expect(PossibleAgentRule.finding(for: activity) == .notProposed(.anotherPersons))
    }

    @Test func `an interpreter in a bundle of its own is proposed as shared, each script by its own work`() throws {
        var driver = SeamDriver()
        let window = Self.terminal(in: &driver)
        let outer = driver.world.start(600, .python, parent: window.shell)
        let inner = driver.world.start(601, .python, parent: outer)
        driver.world.start(602, .shell, parent: inner)
        driver.run()
        #expect(Self.candidate(behind: inner, in: driver) == inner)
        let proposal = try PossibleAgentFixture.proposal(Self.activity(of: inner, in: driver, contacts: [inner]))
        #expect(proposal?.knownBy == .sharedInterpreter)
        let outerActivity = try Self.activity(of: outer, in: driver, contacts: [inner])
        #expect(PossibleAgentRule.finding(for: outerActivity) == .notProposed(.noProviderSeen))
    }

    @Test func `a program whose chain is not whole may be in a session, so it is not known`() throws {
        var driver = SeamDriver()
        let helper = driver.world.start(600, .helper, unknownParent: true)
        driver.world.start(601, .shell, parent: helper)
        driver.run()
        let activity = try Self.activity(of: helper, in: driver, contacts: [helper])
        #expect(PossibleAgentRule.finding(for: activity) == .notKnown(.session))
    }
}
