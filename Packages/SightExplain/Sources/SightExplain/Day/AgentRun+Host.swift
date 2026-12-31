// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightActorsSessions
import SightCore

extension AgentRun.Host {
    /// While the host runs, its own signature can name it even where it made no connection. Otherwise the observed
    /// name must be readable and whole (`HostApp.displayName`). A shell or interpreter with no app above it is left
    /// out (`ScriptRunner`).
    init(of session: AgentSession, apps: AgentMatcher.Apps) {
        let name = session.host.displayName.map { ObservedString($0) }
        self = switch session.host {
        case .app where session.hostHasExited, .program where session.hostHasExited, .launchd: .none
        case let .app(host, _): apps.recognize(host.signing).map(Self.recognized) ?? name.map(Self.app) ?? .notKnown
        case let .program(host) where ScriptRunner(of: host) != nil: .none
        case .program: name.map(Self.program) ?? .notKnown
        case .notKnown: .notKnown
        }
    }
}

extension AgentSession {
    /// Where the app is that it runs inside, while that app's process runs, or `nil` where no app hosts it.
    var runningHostBundle: ObservedString? {
        guard case let .app(_, bundlePath) = host, !hostHasExited else { return nil }
        return bundlePath
    }
}
