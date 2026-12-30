// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightActorsSessions
import SightCore

extension AgentRun.Host {
    /// What a session of the engine's runs inside: its host while that runs. One whose name cannot be read, or may have
    /// been cut, is no more than not known (`HostApp.displayName`). A shell or an interpreter with no app above it is
    /// said as nothing: "Inside zsh" is true, and tells a person nothing (`ScriptRunner`).
    init(of session: AgentSession) {
        let name = session.host.displayName.map { ObservedString($0) }
        self = switch session.host {
        case .app where session.hostHasExited, .program where session.hostHasExited, .launchd: .none
        case .app: name.map(Self.app) ?? .notKnown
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
