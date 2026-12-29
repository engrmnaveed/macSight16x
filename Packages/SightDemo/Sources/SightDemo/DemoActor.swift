// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// Who is behind a set of sample processes: an agent, a bot, an app or macOS.
///
/// An agent or a bot is here in one of its sessions, with that session's project, activity and processes. In another
/// session it is another value with the same identifier and name, so nothing finds a session by either: the process it
/// started from, the first of `processes`, tells two sessions apart.
///
/// A stand-in for the actor and session model that M2 builds from the agent registry and the process tree.
/// Demo mode states the attribution as data, because the copy guide's sample agents have no fingerprints and
/// none are invented for them.
public struct DemoActor: Sendable, Codable, Hashable {
    /// What kind of actor it is.
    public enum Kind: String, Sendable, Codable, Hashable, CaseIterable {
        /// A coding agent that works in a project.
        case agent
        /// A program that runs on its own, always on.
        case bot
        /// An ordinary app.
        case app
        /// macOS itself.
        case system
        /// A program that may be an agent, until the person says what it is. It is never called an agent.
        case possibleAgent
    }

    /// What the actor is doing at the scenario's "now".
    public enum Activity: Sendable, Codable, Hashable {
        /// It has a connection open now.
        case working
        /// Its last connection ended at this time and nothing is open.
        case idle(since: Date)
        /// It has been running since this time.
        case alwaysOn(since: Date)
        /// Apps, macOS and a possible agent have no session to be working or idle in.
        case notTracked
    }

    /// Identifies the actor, the same in each of its sessions.
    public let id: ActorID

    /// The name shown for it. Untrusted, as a name read from an app's bundle or a data file will be.
    public let name: ObservedString

    /// What kind of actor it is.
    public let kind: Kind

    /// The project it is working in, or `nil` when it has none. Untrusted, as it comes from a folder name.
    public let project: ObservedString?

    /// What it is doing at "now".
    public let activity: Activity

    /// Its processes, the one it started from first.
    public let processes: [ProcessKey]

    /// Makes an actor from its fixture data.
    public init(
        id: ActorID,
        name: ObservedString,
        kind: Kind,
        project: ObservedString?,
        activity: Activity,
        processes: [ProcessKey]
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.project = project
        self.activity = activity
        self.processes = processes
    }
}
