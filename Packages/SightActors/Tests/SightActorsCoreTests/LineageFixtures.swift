// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import Testing

// Fixtures for the lineage resolver. Every program, path, team and signing identifier here is made up.
// Nothing was observed on a real machine, and nothing claims to be a real agent's fingerprint: the agents
// are recognized by invented signing identities, and generic tools keep their usual names only.

/// A made-up program: where it lives and who signed it.
struct Program {
    var path: Observed<ObservedString>
    var signing: Observed<SigningIdentity>

    /// A program signed by a team, as third-party software is.
    static func team(_ path: String, id: String, team: String = "EXAMPLETM1") -> Program {
        Program(
            path: .known(ObservedString(path)),
            signing: .known(
                SigningIdentity(
                    signingIdentifier: ObservedString(id),
                    teamIdentifier: ObservedString(team),
                    isPlatformBinary: false,
                    isAdHoc: false,
                    validity: .anchoredToApple
                )
            )
        )
    }

    /// A program that is part of the operating system.
    static func platform(_ path: String, id: String) -> Program {
        Program(
            path: .known(ObservedString(path)),
            signing: .known(
                SigningIdentity(
                    signingIdentifier: ObservedString(id),
                    teamIdentifier: nil,
                    isPlatformBinary: true,
                    isAdHoc: false,
                    validity: .anchoredToApple
                )
            )
        )
    }

    /// A program signed ad hoc, with no identity behind the signature. It is intact, but no certificate leads
    /// from it to Apple.
    static func adHoc(_ path: String, id: String) -> Program {
        Program(
            path: .known(ObservedString(path)),
            signing: .known(
                SigningIdentity(
                    signingIdentifier: ObservedString(id),
                    teamIdentifier: nil,
                    isPlatformBinary: false,
                    isAdHoc: true,
                    validity: .validWithoutAppleAnchor
                )
            )
        )
    }

    // Agents. The fixture recognizer knows these by team and signing identifier.
    static let agent = team("/opt/example/bin/example-agent", id: "com.example.agent")
    static let otherAgent = team("/opt/example/bin/other-agent", id: "com.example.other-agent", team: "EXAMPLETM2")
    static let agentProxy = team("/opt/example/lib/example-agent-proxy", id: "com.example.agent.proxy")

    /// An ad hoc program at the path the path-recognized agent's rule names.
    static let pathAgent = adHoc(FixtureRecognizer.pathAgentPath, id: "example-path-agent")

    /// Carries the agent's name and path but another signature: what a look-alike would be.
    static let agentLookAlike = adHoc("/opt/example/bin/example-agent", id: "example-agent")

    // Platform tools.
    static let zsh = platform("/bin/zsh", id: "com.example.zsh")
    static let posixShell = platform("/bin/sh", id: "com.example.sh")
    static let login = platform("/usr/bin/login", id: "com.example.login")
    static let curl = platform("/usr/bin/curl", id: "com.example.curl")
    static let git = platform("/usr/bin/git", id: "com.example.git")
    static let gitRemote = platform("/usr/libexec/example-git-remote", id: "com.example.git-remote")
    static let ssh = platform("/usr/bin/ssh", id: "com.example.ssh")
    static let nohup = platform("/usr/bin/nohup", id: "com.example.nohup")
    static let systemDaemon = platform("/usr/libexec/example-daemon", id: "com.example.daemon")
    static let webNetworking = platform(
        "/System/Library/Frameworks/ExampleWeb.framework/XPCServices/ExampleWebNetworking.xpc"
            + "/Contents/MacOS/ExampleWebNetworking",
        id: "com.example.web.networking"
    )

    // Third-party tools with no app bundle.
    static let node = team("/opt/example/bin/node", id: "com.example.node", team: "EXAMPLETM3")
    static let tmux = team("/opt/example/bin/tmux", id: "com.example.tmux", team: "EXAMPLETM3")
    static let worker = team("/opt/example/bin/example-worker", id: "com.example.worker", team: "EXAMPLETM3")

    /// Apps.
    static let terminal = team(
        "/Applications/Example Terminal.app/Contents/MacOS/Example Terminal",
        id: "com.example.terminal",
        team: "EXAMPLETM4"
    )
    static let editor = team(
        "/Applications/Example Editor.app/Contents/MacOS/Example Editor",
        id: "com.example.editor",
        team: "EXAMPLETM5"
    )
    static let editorHelper = team(
        "/Applications/Example Editor.app/Contents/Frameworks/Example Editor Helper.app"
            + "/Contents/MacOS/Example Editor Helper",
        id: "com.example.editor.helper",
        team: "EXAMPLETM5"
    )
    static let editorAgent = team(
        "/Applications/Example Editor.app/Contents/Resources/agent/example-editor-agent",
        id: "com.example.editor.agent",
        team: "EXAMPLETM5"
    )
    static let browser = team(
        "/Applications/Example Browser.app/Contents/MacOS/Example Browser",
        id: "com.example.browser",
        team: "EXAMPLETM6"
    )
    static let browserHelper = team(
        "/Applications/Example Browser.app/Contents/Frameworks/Example Browser Helper.app"
            + "/Contents/MacOS/Example Browser Helper",
        id: "com.example.browser.helper",
        team: "EXAMPLETM6"
    )
    static let containers = team(
        "/Applications/Example Containers.app/Contents/MacOS/Example Containers",
        id: "com.example.containers",
        team: "EXAMPLETM7"
    )
    static let containersNetworking = team(
        "/Applications/Example Containers.app/Contents/Resources/bin/example-vmnet",
        id: "com.example.containers.vmnet",
        team: "EXAMPLETM7"
    )
    static let containersCLI = team(
        "/Applications/Example Containers.app/Contents/Resources/bin/example-ctl",
        id: "com.example.containers.ctl",
        team: "EXAMPLETM7"
    )
    static let assistant = team(
        "/Applications/Example Assistant.app/Contents/MacOS/Example Assistant",
        id: "com.example.assistant",
        team: "EXAMPLETM8"
    )
    static let assistantFetcher = team(
        "/Applications/Example Assistant.app/Contents/XPCServices/Example Fetcher.xpc/Contents/MacOS/Example Fetcher",
        id: "com.example.assistant.fetcher",
        team: "EXAMPLETM8"
    )

    /// A program the provider could not read anything about.
    static let unreadable = Program(path: .unknown(.notReported), signing: .unknown(.notReported))
}

/// Recognizes the made-up agents by team and signing identifier, the strongest rule. Nothing else.
struct FixtureRecognizer: SessionRootRecognizer {
    static let exampleAgent = AgentKey(rawValue: "example-agent")
    static let otherAgent = AgentKey(rawValue: "other-agent")
    static let editorAgent = AgentKey(rawValue: "example-editor-agent")
    static let assistant = AgentKey(rawValue: "example-assistant")
    static let pathAgent = AgentKey(rawValue: "example-path-agent")

    /// Where the agent recognized by its path alone lives. Whatever can write a file to that folder is recognized as
    /// this agent: that is what a path rule is worth.
    static let pathAgentPath = "/opt/example/tools/example-path-agent"

    private static let known: [String: AgentKey] = [
        "EXAMPLETM1 com.example.agent": exampleAgent,
        "EXAMPLETM2 com.example.other-agent": otherAgent,
        "EXAMPLETM5 com.example.editor.agent": editorAgent,
        "EXAMPLETM8 com.example.assistant": assistant,
    ]

    func sessionRoot(_ process: ObservedProcess) -> AgentMatch? {
        let answer = Self.answer(process)
        // Every record a fixture puts to this recognizer is put to the registry file that states the same agents
        // too (M2-05, `RegistryEquivalenceTests`). The resolver reads a recognizer only through this answer, so
        // where the two agree on every record, the resolver gives every fixture the same answer with either.
        if FixtureRegistry.matcher.sessionRoot(process) != answer {
            Issue.record("The registry file stating the fixture's agents answers this record differently.")
        }
        return answer
    }

    private static func answer(_ process: ObservedProcess) -> AgentMatch? {
        // The weaker kind: a name with a path constraint, which anything at that path satisfies.
        if case let .known(path) = process.executablePath, path.untrusted == Self.pathAgentPath {
            return AgentMatch(agent: pathAgent, rule: .executablePath)
        }
        guard case let .known(signing) = process.signing,
              let team = signing.teamIdentifier, let identifier = signing.signingIdentifier,
              signing.validity == .anchoredToApple,
              let agent = Self.known["\(team.untrusted) \(identifier.untrusted)"]
        else { return nil }
        return AgentMatch(agent: agent, rule: .codeSignature)
    }
}

/// A recognizer with a bug: it claims a signature match for anything at the agent's path.
struct CarelessRecognizer: SessionRootRecognizer {
    func sessionRoot(_ process: ObservedProcess) -> AgentMatch? {
        guard case let .known(path) = process.executablePath,
              path.untrusted == "/opt/example/bin/example-agent"
        else { return nil }
        return AgentMatch(agent: FixtureRecognizer.exampleAgent, rule: .codeSignature)
    }
}

/// Builds a process table one process at a time. Start times are whole seconds after an invented boot.
struct Tree {
    static let bootMicroseconds: Int64 = 1_795_000_000_000_000

    /// The first process. The resolver knows it by its pid, never by its name.
    static let launchd = ProcessKey(pid: 1, startMicroseconds: bootMicroseconds)

    static func key(_ pid: Int32, at second: Int64) -> ProcessKey {
        ProcessKey(pid: pid, startMicroseconds: bootMicroseconds + second * 1_000_000)
    }

    private(set) var processes: [ObservedProcess] = []

    /// Adds a process and returns its key.
    @discardableResult
    mutating func add(
        _ pid: Int32,
        at second: Int64,
        parent: ProcessKey,
        _ program: Program,
        responsible: ProcessKey? = nil
    ) -> ProcessKey {
        add(pid, at: second, parent: .known(parent), program, responsible: responsible)
    }

    /// Adds a process whose parent may not be known, and returns its key.
    @discardableResult
    mutating func add(
        _ pid: Int32,
        at second: Int64,
        parent: Observed<ProcessKey>,
        _ program: Program,
        responsible: ProcessKey? = nil
    ) -> ProcessKey {
        let key = Self.key(pid, at: second)
        let started = key.startDate
        processes.append(
            ObservedProcess(
                key: key,
                // The sampling scanner cannot report a responsible process (decision #15); demo can.
                source: responsible == nil ? .sampling : .demo,
                parent: parent,
                ownerUserID: .known(501),
                executablePath: program.path,
                name: program.path.map { ObservedString(($0.untrusted as NSString).lastPathComponent) },
                signing: program.signing,
                workingDirectory: .unknown(.notReported),
                responsible: responsible.map { .known($0) } ?? .unknown(.notCovered),
                firstSeen: started,
                lastSeen: started,
                exit: nil
            )
        )
        return key
    }

    /// The table as it stands.
    var snapshot: ProcessSnapshot {
        ProcessSnapshot(processes)
    }

    /// Removes processes that have exited.
    mutating func remove(_ keys: ProcessKey...) {
        processes.removeAll { keys.contains($0.key) }
    }

    /// Changes the parent a process reports, as a provider that reads it live sees after re-parenting.
    mutating func reparent(_ key: ProcessKey, to parent: ProcessKey) {
        for index in processes.indices where processes[index].key == key {
            processes[index].parent = .known(parent)
        }
    }

    /// Keeps a process's record but marks it exited, as a provider that holds on to records for a while does.
    mutating func markExited(_ key: ProcessKey, at second: Int64) {
        for index in processes.indices where processes[index].key == key {
            processes[index].exit = ProcessExit(time: Self.key(key.pid, at: second).startDate, isExact: false)
        }
    }

    /// Replaces a process's program, keeping its key, as `exec` does.
    mutating func exec(_ key: ProcessKey, _ program: Program) {
        for index in processes.indices where processes[index].key == key {
            processes[index].executablePath = program.path
            processes[index].name = program.path.map { ObservedString(($0.untrusted as NSString).lastPathComponent) }
            processes[index].signing = program.signing
        }
    }
}

extension Tree {
    /// When the fixtures' memories began: a second before the invented boot, so before every process a fixture
    /// starts.
    static let memoryBegan = Date(timeIntervalSince1970: Double(bootMicroseconds) / 1_000_000 - 1)
}

extension AttributionMemory {
    /// A memory that began before every process a fixture starts, as an owner that resolves processes as they
    /// appear from the first one would have. Tests about a memory made later pass `began` themselves.
    init(capacity: Int = AttributionMemory.defaultCapacity) {
        self.init(capacity: capacity, began: Tree.memoryBegan)
    }
}

/// Short names for the tests.
enum Fixture {
    static let resolver = LineageResolver(recognizer: FixtureRecognizer())

    /// Resolves with fresh memory, for tests that only need one answer.
    static func resolve(_ key: ProcessKey, in tree: Tree) -> Attribution {
        var memory = AttributionMemory()
        return resolver.resolve(key, in: tree.snapshot, memory: &memory)
    }

    static func session(
        _ root: ProcessKey,
        _ agent: AgentKey = FixtureRecognizer.exampleAgent,
        rule: MatchRule = .codeSignature
    ) -> AttributedActor {
        .session(Self.root(root, agent, rule: rule))
    }

    /// A session, by its root process, agent and kind of rule.
    static func root(
        _ process: ProcessKey,
        _ agent: AgentKey = FixtureRecognizer.exampleAgent,
        rule: MatchRule = .codeSignature
    ) -> SessionRoot {
        SessionRoot(process: process, agent: agent, rule: rule)
    }

    /// A complete chain of enclosing sessions, outermost first.
    static func inside(_ sessions: SessionRoot..., leftOut: Int = 0) -> SessionChain {
        SessionChain(sessions: sessions, leftOut: leftOut, isComplete: true)
    }

    static func app(_ bundlePath: String) -> AttributedActor {
        .app(bundlePath: ObservedString(bundlePath))
    }

    static func program(_ program: Program) -> AttributedActor {
        guard case let .known(path) = program.path else { return .notKnown(.notReported) }
        return .program(path: path)
    }

    /// The person's own terminal window: launchd → terminal app → login → shell. Returns the shell.
    static func terminalShell(in tree: inout Tree, firstPid: Int32 = 500) -> ProcessKey {
        let terminal = tree.add(firstPid, at: 10, parent: Tree.launchd, .terminal)
        let login = tree.add(firstPid + 1, at: 11, parent: terminal, .login)
        return tree.add(firstPid + 2, at: 12, parent: login, .zsh)
    }
}
