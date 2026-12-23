// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
@testable import SightActorsSessions
import SightCore
@testable import SightFlows
import Testing

/// A session of the tests, by who listed its agent and by the program it was recognized by.
enum RootKind: CaseIterable, CustomTestStringConvertible {
    /// An agent whose program is on no list.
    case agent
    /// One of the registry's, whose program has a listed browser's signature.
    case listed
    /// One the person added, whose program is in an app that opens web links.
    case toldOpener
    /// One of the registry's in such an app, which is no browser's by that alone.
    case registryOpener

    /// Whether it is a browser's by the list of the tests (`MadeProcess.browsers`).
    var isBrowsers: Bool {
        self == .listed || self == .toldOpener
    }

    var root: SessionRoot {
        SessionRoot(
            process: MadeProcess(pid: 9).key,
            agent: self == .toldOpener ? MadeSession.toldKey : Fixture.agentKey,
            rule: .codeSignature
        )
    }

    /// The program it was recognized by.
    var program: SessionRootProgram {
        switch self {
        case .agent: MadeSession.agentProgram
        case .listed: MadeSession.listedProgram
        case .toldOpener, .registryOpener: MadeSession.openerProgram
        }
    }

    /// The same program before its signature was read.
    var unsigned: SessionRootProgram {
        SessionRootProgram(path: program.path, signing: .unknown(.notReported))
    }

    var testDescription: String {
        switch self {
        case .agent: "an agent"
        case .listed: "an agent with a listed browser's signature"
        case .toldOpener: "an agent the person added, in an app that opens web links"
        case .registryOpener: "an agent of the registry, in an app that opens web links"
        }
    }

    /// A process of the session, which the seam says with this or another word about the root's program. The signature
    /// of the process itself is known at `signedAt`.
    func process(
        _ pid: Int32,
        _ made: MadeProcess? = nil,
        root program: SessionRootProgram? = nil,
        signedAt: Double = 0
    ) -> MadeProcess {
        var process = made ?? MadeProcess(pid: pid)
        process.session = root
        process.rootProgram = program ?? self.program
        process.signedAt = signedAt
        return process
    }

    /// The session as the feed tells it.
    func session(_ program: SessionRootProgram? = nil) -> AgentSession {
        MadeSession(root: root, rootProgram: program ?? self.program).session
    }
}
