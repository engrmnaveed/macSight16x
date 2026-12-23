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
            inAgentsSessions: inAgentsSessions(below, ofTheAppOf: candidate, in: driver),
            attribution: driver.seam.attribution(of: key),
            runsProgramSince: candidate.firstSeen,
            isAnotherPersons: .known(isAnotherPersons),
            browser: .known(.notABrowser),
            isInRegistry: .known(EngineRegistry.matcher().recognize(candidate) != nil),
            personsAnswer: .known(nil),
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

    /// Which of the candidate app's own processes are in an agent's session, as `ProgramActivity` asks for it: not
    /// known while one of them has no answer, or one that may have lost a session.
    static func inAgentsSessions(
        _ below: [ObservedProcess],
        ofTheAppOf candidate: ObservedProcess,
        in driver: SeamDriver
    ) -> Observed<Set<ProcessKey>> {
        var found: Set<ProcessKey> = []
        for process in below where OwnProgram.isSameApp(process, as: candidate) {
            guard case let .answered(answer) = driver.seam.attribution(of: process.key) else {
                return .unknown(.notReported)
            }
            if answer.attribution.session != nil {
                found.insert(process.key)
            } else if answer.mayHaveLostSession || answer.attribution.walkEnd != .launchd {
                return .unknown(.notReported)
            }
        }
        return .known(found)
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
        #expect(activity.inAgentsSessions == .known([agent, helper]))
        #expect(PossibleAgentRule.finding(for: activity) == .notProposed(.noProviderSeen))

        // With a contact of its own, it is proposed for its own work alone, and the agent it ships is no tool.
        let own = try PossibleAgentFixture.proposal(Self.activity(of: chat, in: driver, contacts: [chat]))
        #expect(own?.tools.map(\.path.untrusted) == ["/bin/zsh"])
    }

    @Test func `nor is it while Sight has not worked out yet that the agent is one`() throws {
        var driver = SeamDriver()
        let chat = driver.world.start(500, .chat)
        driver.world.start(501, .shell, parent: chat)
        driver.world.tick()
        // Not settled, so the agent of this moment has no answer yet, while the app has its own.
        let bundled = EngineProgram.signed(
            "/Applications/Example Chat.app/Contents/Resources/bin/example-agent", "com.example.agent",
            team: "EXAMPLETM1"
        )
        let agent = driver.world.start(502, bundled, parent: chat)
        driver.world.start(503, .shell, parent: agent)
        driver.run(settling: false)
        #expect(driver.seam.attribution(of: agent) == .notYetResolved)
        guard case .answered = driver.seam.attribution(of: chat) else {
            Issue.record("the app has no answer")
            return
        }
        let early = try Self.activity(of: chat, in: driver, contacts: [agent])
        #expect(PossibleAgentRule.finding(for: early) == .notKnown(.session))

        driver.run()
        let settled = try Self.activity(of: chat, in: driver, contacts: [agent])
        #expect(PossibleAgentRule.finding(for: settled) == .notProposed(.noProviderSeen))
    }

    @Test func `a script run by an editor's own interpreter in a terminal is proposed, never the editor`() throws {
        var driver = SeamDriver()
        let editor = driver.world.start(400, .chat)
        let window = Self.terminal(in: &driver)
        let script = driver.world.start(600, .inChat("node"), parent: window.shell)
        driver.world.start(601, .shell, parent: script)
        driver.run()
        #expect(Self.candidate(behind: script, in: driver) == script)
        let proposal = try PossibleAgentFixture.proposal(Self.activity(of: script, in: driver, contacts: [script]))
        #expect(proposal?.process == script)
        #expect(proposal?.program == .program(
            path: ObservedString("/Applications/Example Chat.app/Contents/Resources/bin/node")
        ))
        #expect(proposal?.knownBy == .sharedInterpreter)
        for other in [editor, window.terminal, window.shell] {
            let activity = try Self.activity(of: other, in: driver, contacts: [script])
            #expect(PossibleAgentFixture.proposal(activity) == nil)
        }
    }

    @Test func `nor is the editor when the script runs in the editor's own terminal`() throws {
        var driver = SeamDriver()
        let editor = driver.world.start(400, .chat)
        let shell = driver.world.start(401, .shell, parent: editor)
        let script = driver.world.start(402, .inChat("node"), parent: shell)
        driver.world.start(403, .git, parent: script)
        driver.run()
        #expect(Self.candidate(behind: script, in: driver) == script)
        for above in [editor, shell] {
            let activity = try Self.activity(of: above, in: driver, contacts: [script])
            #expect(PossibleAgentFixture.proposal(activity) == nil)
        }
        let activity = try Self.activity(of: editor, in: driver, contacts: [script])
        #expect(PossibleAgentRule.finding(for: activity) == .notProposed(.noProviderSeen))
        let own = try Self.activity(of: script, in: driver, contacts: [script])
        #expect(PossibleAgentRule.finding(for: own) == .notProposed(.tooFewToolsSeen))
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

// MARK: When Sight may have lost a session

extension PossibleAgentCandidateTests {
    /// Starts a program that the rule proposes when nothing is in doubt, and what the rule says of it.
    static func finding(
        _ pid: Int32,
        under parent: ProcessKey? = nil,
        in driver: inout SeamDriver
    ) throws -> PossibleAgentFinding {
        driver.world.tick()
        let helper = driver.world.start(pid, .helper, parent: parent)
        driver.world.start(pid + 1, .shell, parent: helper)
        driver.run()
        return try PossibleAgentRule.finding(for: activity(of: helper, in: driver, contacts: [helper]))
    }

    @Test func `after a new registry file, a program under a terminal opened before it is judged as before`() throws {
        var driver = SeamDriver()
        let window = Self.terminal(in: &driver)
        // A second tab, whose shell ran another agent the file in use does not know, and is a shell again.
        let secondTab = driver.world.start(520, .shell, parent: window.shell)
        driver.seam.replaceRecognizer(EngineRegistry.matcher(other: false))
        driver.run()
        for program in [EngineProgram.otherAgent, .shell] {
            driver.world.tick()
            driver.world.exec(secondTab, program)
            driver.run()
        }
        let before = try Self.finding(600, under: window.shell, in: &driver)
        #expect(PossibleAgentReference.Answer(before) == .proposed)

        driver.seam.replaceRecognizer(EngineRegistry.matcher(sequence: 2))
        // The program that was running then, and one started later in the same terminal.
        let helper = try #require(driver.world.records.keys.first { $0.pid == 600 })
        driver.run()
        let theSame = try Self.activity(of: helper, in: driver, contacts: [helper])
        #expect(PossibleAgentReference.Answer(PossibleAgentRule.finding(for: theSame)) == .proposed)
        let underTheOld = try Self.finding(610, under: window.shell, in: &driver)
        #expect(PossibleAgentReference.Answer(underTheOld) == .proposed)
        // In the second tab there may have been a session, which the new file would have found: that stays not known.
        #expect(try Self.finding(620, under: secondTab, in: &driver) == .notKnown(.session))
        let afresh = try Self.finding(630, in: &driver)
        #expect(PossibleAgentReference.Answer(afresh) == .proposed)
    }

    @Test func `after a new registry file, an app one of whose helpers had exited is judged as before`() throws {
        var driver = SeamDriver()
        let app = driver.world.start(600, .chat)
        let ended = driver.world.start(601, .chatHelper("Example Chat Helper"), parent: app)
        driver.world.start(602, .shell, parent: app)
        driver.run()
        driver.world.tick()
        driver.world.exit(ended)
        driver.run()
        let before = try PossibleAgentRule.finding(for: Self.activity(of: app, in: driver, contacts: [app]))
        #expect(PossibleAgentReference.Answer(before) == .proposed)

        driver.seam.replaceRecognizer(EngineRegistry.matcher(sequence: 2))
        // Until the change is applied, the helper's answer is in doubt, and so nothing is said of the app.
        let atOnce = try PossibleAgentRule.finding(for: Self.activity(of: app, in: driver, contacts: [app]))
        #expect(atOnce == .notKnown(.session))
        driver.run()
        let after = try PossibleAgentRule.finding(for: Self.activity(of: app, in: driver, contacts: [app]))
        #expect(PossibleAgentReference.Answer(after) == .proposed)
    }

    @Test func `once Sight had to let go of one process of a session, no program is known to be in none`() throws {
        var limits = SessionEngineLimits()
        limits.memoryCapacity = 2
        var driver = SeamDriver(limits: limits)
        let before = try Self.finding(600, in: &driver)
        #expect(PossibleAgentReference.Answer(before) == .proposed)
        for pid in 700 ..< 703 {
            driver.world.start(Int32(pid), .agent)
        }
        driver.run()
        #expect(driver.seam.engine.memory.evictions == 1)
        #expect(try Self.finding(610, in: &driver) == .notKnown(.session))
    }
}
