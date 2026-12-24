// SPDX-License-Identifier: Apache-2.0

import GRDB
import SightActorsCore
import SightActorsSessions
import SightCore
@testable import SightFlows
@testable import SightStore

/// A made-up agent's session by the program it was recognized by, and what the browsers' list of the pipeline's tests
/// (`PipelineProgram.browsers`) says of it.
enum MadeRoot: Int, CaseIterable {
    /// An agent of the registry whose program has a listed browser's signature.
    case signed
    /// Agents the person added: one in a listed app, and one elsewhere with a listed browser's signature.
    case added, addedSigned
    /// An agent whose program's signature is missing, and one of whose program nothing is known.
    case unsigned, notKnown
    /// An agent of the registry in a listed app, with a signature of its own.
    case inApp
    /// Agents whose programs are no browser's, and a second session of one of them.
    case honest, addedHonest, addedAgain
    /// One the person added, the place of whose program the store let go of when it was old.
    case pathGone

    static let browsers = PipelineProgram.browsers

    /// Whether where it connected is cleared by that list.
    var isCleared: Bool {
        switch self {
        case .signed, .added, .addedSigned, .unsigned, .notKnown: true
        case .inApp, .honest, .addedHonest, .addedAgain, .pathGone: false
        }
    }

    /// The agent: every session of the person's is of one, and every other of one of the registry.
    var session: SessionRoot {
        let agent = switch self {
        case .added, .addedSigned, .addedHonest, .addedAgain, .pathGone: ToldLife.session.agent
        case .signed, .unsigned, .notKnown, .inApp, .honest: Made.root().agent
        }
        return SessionRoot(process: Made.processKey(4100 + Int32(rawValue)), agent: agent, rule: .codeSignature)
    }

    /// The program as whoever stores it gave it, while no list held it.
    var program: FlowRootProgram {
        let path = switch self {
        case .added, .inApp: PipelineProgram.browserBundle + "/Contents/MacOS/agent"
        case .signed, .addedSigned, .unsigned, .notKnown, .honest, .addedHonest, .addedAgain, .pathGone: Made.rootPath
        }
        let identifier = switch self {
        case .signed, .addedSigned: "com.example.web-helper"
        case .added, .unsigned, .notKnown, .inApp, .honest, .addedHonest, .addedAgain, .pathGone: "com.example.agent"
        }
        return Made.program(
            of: session, path: .known(ObservedString(path)), signing: .known(Made.signing(identifier))
        )
    }

    /// One of its tools, which is no browser's by itself.
    func tool(_ pid: Int32, joinFlags: JoinFlags = []) throws -> FlowAttribution {
        try attribution(of: Made.process(pid), joinFlags: joinFlags)
    }

    func attribution(of process: FlowProcess, joinFlags: JoinFlags = []) throws -> FlowAttribution {
        try Made.agent(session, program: program, process: process, joinFlags: joinFlags)
    }

    /// What its row no longer has of its program, whatever took it away.
    fileprivate var lost: String? {
        let path = "root_path = NULL, root_path_truncated = 0, root_path_unknown = "
        let signing = """
        root_signing_id = NULL, root_signing_id_truncated = 0, root_team_id = NULL, root_team_id_truncated = 0,
        root_platform = NULL, root_ad_hoc = NULL, root_validity = NULL, root_signing_unknown = 2
        """
        return switch self {
        case .unsigned: signing
        case .notKnown: path + "2, " + signing
        case .pathGone: path + "3"
        case .signed, .added, .addedSigned, .inApp, .honest, .addedHonest, .addedAgain: nil
        }
    }
}

extension FlowStoreFixture {
    /// Takes from the stored sessions' rows what some of the made-up ones no longer have.
    func loseRoots() async throws {
        try await flows.pool.write { connection in
            for root in MadeRoot.allCases {
                guard let lost = root.lost else { continue }
                try connection.execute(
                    sql: "UPDATE session SET \(lost) WHERE root_pid = ?", arguments: [root.session.process.pid]
                )
            }
        }
    }
}
