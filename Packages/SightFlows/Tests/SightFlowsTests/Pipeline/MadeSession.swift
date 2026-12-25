// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
@testable import SightFlows

/// A made-up session as the session feed tells it, with its times in seconds of the pipeline's clock.
struct MadeSession {
    /// The person whose Mac it is (`CoreBench`), and another who has a login on it.
    static let person: UInt32 = 501
    static let another: UInt32 = 502

    /// The program of the example agent, which is on no list of browsers.
    static let agentProgram = SessionRootProgram(
        path: .known(ObservedString("/opt/example/bin/example-agent")),
        signing: .known(MadeProcess.signature("com.example.agent", team: "EXAMPLETEAM"))
    )

    /// A program with the signature of the listed program, under another name (`MadeProcess.browsers`).
    static let listedProgram = SessionRootProgram(
        path: .known(ObservedString("/opt/example/bin/web-agent")),
        signing: .known(MadeProcess.helper(1).signing)
    )

    /// The example browser's own program, which is listed by its bundle alone.
    static let openerProgram = SessionRootProgram(
        path: .known(ObservedString("/Applications/Example Browser.app/Contents/MacOS/Example")),
        signing: .known(MadeProcess.browser(1).signing)
    )

    /// The key of an agent the person added, as the engine makes it.
    static let toldKey = AgentKey(
        toldFor: ProgramSignature(storedTeam: "EXAMPLETM1", storedIdentifier: "com.example.told")!
    )

    var root = Fixture.root
    /// The program it was recognized by.
    var rootProgram = agentProgram
    var firstSeen = 0.0
    var firstSeenIsStart = false
    var chain = SessionChain.none
    var host = HostApp.launchd
    var directory: String?
    /// When it was found over; `nil` while it goes on.
    var end: (lastSeen: Double, foundGone: Double)?
    /// Whether its root still runs, while it goes on.
    var isRootRunning = true
    /// The user its root runs as.
    var owner = Observed<UInt32>.known(person)

    static func root(_ pid: Int32) -> SessionRoot {
        SessionRoot(process: MadeProcess(pid: pid).key, agent: Fixture.agentKey, rule: .codeSignature)
    }

    var session: AgentSession {
        var project = SessionProject()
        if let directory, let rule = ProjectRule(home: "/Users/example") {
            project.observe(.known(ObservedString(directory)), rule: rule)
        }
        var session = AgentSession(
            root: root,
            agent: nil,
            registry: RegistryIdentity(sequence: 1, digest: RegistryDigest(bytes: Array(repeating: 1, count: 32))!),
            rootProgram: rootProgram,
            chain: chain,
            replaced: nil,
            rootNowIn: nil,
            strength: .observed,
            firstSeen: CoreBench.streamTime(firstSeen),
            firstSeenIsStart: firstSeenIsStart,
            host: host,
            project: project,
            projectID: directory == nil ? nil : ProjectID(rawValue: Fixture.connectionID(200).rawValue),
            life: end == nil ? .running(heldOpenBy: isRootRunning ? .root : .otherProcessesOfTheAgent)
                : .ended(stillRunning: 0),
            end: end.map {
                AgentSession.End(
                    lastSeen: CoreBench.streamTime($0.lastSeen),
                    foundGone: CoreBench.streamTime($0.foundGone),
                    isExact: false
                )
            },
            activity: SessionActivity(covering: []),
            counts: AgentSession.Counts()
        )
        session.owner = owner
        return session
    }

    /// The same session, over.
    func ended(lastSeen: Double, foundGone: Double) -> MadeSession {
        var over = self
        over.end = (lastSeen, foundGone)
        return over
    }
}
