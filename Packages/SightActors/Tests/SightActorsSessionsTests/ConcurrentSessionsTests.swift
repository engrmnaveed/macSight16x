// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

// Rule 6 (decision #60): concurrent sessions of one agent are separate sessions, each keyed on its `SessionRoot`. They
// are shown apart by project, then start time, then host. The order is total, so a screen never shuffles them.

@Suite("Concurrent sessions of one agent")
struct ConcurrentSessionsTests {
    private func session(
        pid: Int32,
        project: ProjectLabel? = ProjectLabel(name: "acme-api", parent: nil),
        host: HostApp = .launchd,
        start: Int64? = nil,
        agent: String = "example-agent",
        rule: MatchRule = .codeSignature
    ) -> SessionTellApart {
        let key = ProcessKey(pid: pid, startMicroseconds: start ?? SessionFixture.key(pid).startMicroseconds)
        return SessionTellApart(
            root: SessionRoot(process: key, agent: AgentKey(rawValue: agent), rule: rule),
            project: project,
            host: host
        )
    }

    private func app(_ name: String) -> HostApp {
        .app(SessionFixture.hostProcess(1), bundlePath: ObservedString("/Applications/\(name).app"))
    }

    private func pids(_ sessions: [SessionTellApart]) -> [Int32] {
        sessions.sorted().map(\.root.process.pid)
    }

    // Separate sessions.

    @Test func `two sessions of one agent, in one project, are two sessions`() {
        let first = session(pid: 100)
        let second = session(pid: 200)

        #expect(first.root != second.root)
        #expect(Set([first.root, second.root]).count == 2)
        #expect([first.root: "one", second.root: "two"].count == 2)
    }

    @Test func `roots that differ only in the kind of rule stay two sessions`() {
        let bySignature = session(pid: 100, rule: .codeSignature)
        let byPath = session(pid: 100, rule: .executablePath)

        #expect(bySignature.root != byPath.root)
        #expect(Set([bySignature.root, byPath.root]).count == 2)
        #expect(bySignature != byPath)
    }

    @Test func `the same process under another agent is another session`() {
        #expect(session(pid: 100, agent: "one-agent").root != session(pid: 100, agent: "other-agent").root)
    }

    // The order they are shown in: project, then start, then host.

    @Test func `earlier starts come first within one project`() {
        let sessions = [session(pid: 300), session(pid: 100), session(pid: 200)]

        #expect(pids(sessions) == [100, 200, 300])
    }

    @Test func `the start decides, not the pid, which the system reuses`() {
        let sessions = [
            session(pid: 100, start: 1_795_000_002_000_000),
            session(pid: 300, start: 1_795_000_001_000_000),
            session(pid: 200, start: 1_795_000_003_000_000),
        ]

        #expect(pids(sessions) == [300, 100, 200])
    }

    @Test func `projects come first, by name, whatever the start`() {
        let sessions = [
            session(pid: 100, project: ProjectLabel(name: "storefront-web", parent: nil)),
            session(pid: 200, project: ProjectLabel(name: "acme-api", parent: nil)),
        ]

        #expect(pids(sessions) == [200, 100])
    }

    @Test func `names are ordered without regard to letter case`() {
        let sessions = [
            session(pid: 100, project: ProjectLabel(name: "Beta", parent: nil)),
            session(pid: 200, project: ProjectLabel(name: "alpha", parent: nil)),
        ]

        #expect(pids(sessions) == [200, 100])
    }

    @Test func `projects of one name are ordered by parent, and one with no parent comes first`() {
        let sessions = [
            session(pid: 100, project: ProjectLabel(name: "acme-api", parent: .named("other"))),
            session(pid: 200, project: ProjectLabel(name: "acme-api", parent: .named("dev"))),
            session(pid: 300, project: ProjectLabel(name: "acme-api", parent: nil)),
        ]

        #expect(pids(sessions) == [300, 200, 100])
    }

    @Test func `in one project name, none comes first, then the home folder, then the others by name`() {
        let sessions = [
            session(pid: 100, project: ProjectLabel(name: "acme-api", parent: .named("dev"))),
            session(pid: 200, project: ProjectLabel(name: "acme-api", parent: .homeFolder)),
            session(pid: 300, project: ProjectLabel(name: "acme-api", parent: nil)),
            session(pid: 400, project: ProjectLabel(name: "acme-api", parent: .named("Archive"))),
        ]

        #expect(pids(sessions) == [300, 200, 400, 100])
    }

    @Test func `sessions with a project come first, then one with no readable name, then one with no project`() {
        let sessions = [
            session(pid: 100, project: nil),
            session(pid: 200, project: ProjectLabel(name: nil, parent: .named("dev"))),
            session(pid: 300, project: ProjectLabel(name: "acme-api", parent: nil)),
        ]

        #expect(pids(sessions) == [300, 200, 100])
    }

    @Test func `at one start the host decides, by name, and a host with no name comes last`() {
        let same: Int64 = 1_795_000_000_000_000
        let sessions = [
            session(pid: 100, host: .launchd, start: same),
            session(pid: 200, host: app("Zed Terminal"), start: same),
            session(pid: 300, host: app("Alpha Terminal"), start: same),
        ]

        #expect(pids(sessions) == [300, 200, 100])
    }

    @Test func `at one start and one host, the process decides`() {
        let same: Int64 = 1_795_000_000_000_000
        let sessions = [session(pid: 300, start: same), session(pid: 100, start: same), session(pid: 200, start: same)]

        #expect(pids(sessions) == [100, 200, 300])
    }

    @Test func `roots that differ only in the agent or the rule are still ordered`() {
        let start: Int64 = 1_795_000_000_000_000
        let sessions = [
            session(pid: 100, start: start, agent: "b-agent"),
            session(pid: 100, start: start, agent: "a-agent", rule: .executablePath),
            session(pid: 100, start: start, agent: "a-agent", rule: .codeSignature),
        ]
        let ordered = sessions.sorted().map { [$0.root.agent.rawValue, $0.root.rule.rawValue] }

        #expect(ordered == [["a-agent", "codeSignature"], ["a-agent", "executablePath"], ["b-agent", "codeSignature"]])
    }

    @Test(arguments: [
        // An accent written as one character, and as a letter and a combining mark: the second comes first, since
        // its bytes do (0x65 before 0xC3).
        ("cafe\u{301}-agent", "caf\u{E9}-agent"),
        // The letter K, and the Kelvin sign.
        ("K-agent", "\u{212A}-agent"),
        // The letter A with a ring, and the Angstrom sign.
        ("\u{C5}-agent", "\u{212B}-agent"),
    ])
    func `agent keys that read the same but differ in bytes are put in one order, by their bytes`(
        first: String,
        second: String
    ) {
        // Swift's == on text calls these equal, and its < puts neither before the other.
        #expect(first == second)
        let sooner = session(pid: 100, start: 1_795_000_000_000_000, agent: first)
        let later = session(pid: 100, start: 1_795_000_000_000_000, agent: second)

        #expect(sooner != later)
        #expect(sooner < later)
        #expect(!(later < sooner))
        #expect([sooner, later].sorted() == [sooner, later])
        #expect([later, sooner].sorted() == [sooner, later])
    }

    @Test func `every order the sessions arrive in gives the one order`() {
        let sessions = [
            session(pid: 400, project: nil),
            session(pid: 100, project: ProjectLabel(name: "acme-api", parent: .named("dev")), host: app("Terminal")),
            session(pid: 300, project: ProjectLabel(name: "acme-api", parent: .named("dev")), host: .launchd),
            session(pid: 200, project: ProjectLabel(name: "web", parent: nil)),
        ]
        let expected = sessions.sorted()

        for first in sessions.indices {
            for second in sessions.indices where second != first {
                let rest = sessions.indices.filter { $0 != first && $0 != second }
                for arrangement in [[first, second] + rest, [first, second] + rest.reversed()] {
                    #expect(arrangement.map { sessions[$0] }.sorted() == expected)
                }
            }
        }
    }

    @Test func `no session comes before itself`() {
        let one = session(pid: 100)

        #expect(!(one < one))
    }

    @Test func `what tells sessions apart prints no name and no path`() {
        let tell = session(
            pid: 100,
            project: ProjectLabel(name: "canary-q7z", parent: .named("canary-parent")),
            host: .app(SessionFixture.hostProcess(1), bundlePath: ObservedString("/Applications/Canary-Q7Z.app"))
        )

        for text in ProjectFixture.representations(of: tell) {
            #expect(!text.localizedCaseInsensitiveContains("canary"))
        }
    }
}
