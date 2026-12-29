// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightActorsSessions
import SightCore

extension AgentRun.Host {
    /// What a session of the engine's runs inside: its host while that runs. One whose name cannot be read, or may have
    /// been cut, is no more than not known (`HostApp.displayName`).
    init(of session: AgentSession) {
        let name = session.host.displayName.map { ObservedString($0) }
        self = switch session.host {
        case .app where session.hostHasExited, .program where session.hostHasExited, .launchd: .none
        case .app: name.map(Self.app) ?? .notKnown
        case .program: name.map(Self.program) ?? .notKnown
        case .notKnown: .notKnown
        }
    }
}
