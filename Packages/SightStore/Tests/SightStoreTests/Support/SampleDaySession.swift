// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore

/// A session of the sample day as the session engine finds it on a Mac with the sampling provider alone.
struct SampleDaySession {
    /// When its first process began, in seconds from the day's midnight.
    let began: Double

    private let root: SessionRoot
    private let program: SessionRootProgram
    private let registry: RegistryIdentity
    private var project = SessionProject()

    /// The session of an actor's first process, in the folder of its project if it has one.
    init?(_ root: SessionRoot, _ program: SessionRootProgram, project name: String?, midnight: Date) {
        guard let rule = ProjectRule(home: "/Users/example"),
              let digest = RegistryDigest(bytes: Array(repeating: 1, count: 32))
        else { return nil }
        began = root.process.startDate.timeIntervalSince(midnight)
        self.root = root
        self.program = program
        registry = RegistryIdentity(sequence: 1, digest: digest)
        if let name {
            project.observe(.known(ObservedString("/Users/example/work/\(name)")), rule: rule)
        }
    }

    /// The look that finds it, in seconds from midnight, where Sight looks every `interval` seconds: the first after
    /// its process began finds that, and the next one has its signature.
    func found(every interval: Int) -> Int {
        (Int(began / Double(interval)) + 2) * interval
    }

    /// The engine's word on it, first seen at a moment of the provider's clock.
    func seen(at moment: Date) -> AgentSession {
        AgentSession(
            root: root,
            agent: nil,
            registry: registry,
            rootProgram: program,
            chain: .none,
            replaced: nil,
            rootNowIn: nil,
            strength: .observed,
            firstSeen: moment,
            firstSeenIsStart: false,
            host: .launchd,
            project: project,
            projectID: nil,
            life: .running(heldOpenBy: .root),
            end: nil,
            activity: SessionActivity(covering: [.process]),
            counts: AgentSession.Counts(),
            gaps: AgentSession.Gaps()
        )
    }
}
