// SPDX-License-Identifier: Apache-2.0

import ProbeKit

/// One process in an invented machine.
struct InventedProcess: Sendable {
    var parent: Int32
    var path: String?
    var signing: SigningFacts?
}

/// A source of facts that holds invented records and reads nothing from the Mac. Every program, identifier and
/// folder in it is made up: `com.example.*`, team `EXAMPLETM1`, `/opt/example/...`, home `/Users/example`.
struct InventedSystem: ProcessSource {
    var homeFolders: [String] = ["/Users/example"]
    var processes: [Int32: InventedProcess]
    var parentNotRead: [Int32: ReadFailure] = [:]
    var childrenNotRead: [Int32: ReadFailure] = [:]

    func parentID(of pid: Int32) -> Observation<Int32> {
        if let failure = parentNotRead[pid] {
            return .notRead(failure)
        }
        guard let process = processes[pid] else {
            return .notRead(.noSuchProcess)
        }
        return .read(process.parent)
    }

    func childIDs(of pid: Int32) -> Observation<[Int32]> {
        if let failure = childrenNotRead[pid] {
            return .notRead(failure)
        }
        return .read(processes.filter { $0.value.parent == pid }.map(\.key))
    }

    func executablePath(of pid: Int32) -> Observation<String> {
        guard let path = processes[pid]?.path else {
            return .notRead(.noSuchProcess)
        }
        return .read(path)
    }

    func signing(of pid: Int32) -> Observation<SigningFacts> {
        guard let signing = processes[pid]?.signing else {
            return .notRead(.noSuchProcess)
        }
        return .read(signing)
    }
}

extension SigningFacts {
    /// Signed by the invented team, with a chain to an Apple root.
    static func team(_ identifier: String, team: String = "EXAMPLETM1") -> SigningFacts {
        SigningFacts(
            identifier: identifier,
            teamIdentifier: team,
            isPlatformBinary: false,
            isAdHoc: false,
            appleAnchor: .validAndAnchored
        )
    }

    /// Part of the invented operating system: no team, a platform binary.
    static func platform(_ identifier: String) -> SigningFacts {
        SigningFacts(
            identifier: identifier,
            teamIdentifier: nil,
            isPlatformBinary: true,
            isAdHoc: false,
            appleAnchor: .validAndAnchored
        )
    }

    /// Ad hoc signed, so it names no signer and has no chain to an Apple root.
    static func adHoc(_ identifier: String) -> SigningFacts {
        SigningFacts(
            identifier: identifier,
            teamIdentifier: nil,
            isPlatformBinary: false,
            isAdHoc: true,
            appleAnchor: .validNotAnchored
        )
    }
}

/// The ids of the invented machine below. Five digits, so that a test can tell that none reaches the output.
enum Machine {
    static let launchd: Int32 = 1
    static let terminal: Int32 = 70100
    static let shell: Int32 = 70200
    static let sibling: Int32 = 70210
    static let agent: Int32 = 70300
    static let node: Int32 = 70310
    static let fetch: Int32 = 70311
    static let git: Int32 = 70320
    static let elsewhere: Int32 = 70900

    /// A terminal app, its shell, an agent started from the shell with three descendants, another tool the
    /// shell started, and an app that has nothing to do with any of them.
    static let system = InventedSystem(processes: [
        launchd: InventedProcess(
            parent: 0,
            path: "/opt/example/sbin/example-init",
            signing: .platform("com.example.init")
        ),
        terminal: InventedProcess(
            parent: launchd,
            path: "/opt/example/Applications/Example Terminal.app/Contents/MacOS/example-terminal",
            signing: .team("com.example.terminal")
        ),
        shell: InventedProcess(
            parent: terminal,
            path: "/opt/example/bin/zsh",
            signing: .platform("com.example.shell")
        ),
        sibling: InventedProcess(
            parent: shell,
            path: "/opt/example/bin/unrelated-tool",
            signing: .team("com.example.unrelated")
        ),
        agent: InventedProcess(
            parent: shell,
            path: "/Users/example/.example/bin/example-agent",
            signing: .team("com.example.agent")
        ),
        node: InventedProcess(
            parent: agent,
            path: "/opt/example/bin/node",
            signing: .team("com.example.node", team: "EXAMPLETM2")
        ),
        fetch: InventedProcess(
            parent: node,
            path: "/opt/example/bin/fetch",
            signing: .adHoc("fetch-5555")
        ),
        git: InventedProcess(
            parent: agent,
            path: "/opt/example/bin/git-example",
            signing: .team("com.example.git")
        ),
        elsewhere: InventedProcess(
            parent: launchd,
            path: "/opt/example/Applications/Other.app/Contents/MacOS/other",
            signing: .team("com.example.other")
        ),
    ])
}
