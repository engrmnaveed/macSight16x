// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore

/// Whether what a session was started from still runs (`AgentSession.hostHasExited`).
///
/// The host itself is found once and kept. Its process is followed from then until it exits, by the news of it and by
/// what the table lets go of, which is only ever a process that has exited: so an exit counts however it was learned,
/// seen as it came, given by a resync, or because a resync left the process out.
extension SessionEngine {
    /// Follows the host of a session that starts. One that had exited by then is said to have.
    mutating func followHost(of root: SessionRoot) {
        guard let host = sessions[root]?.host.process else { return }
        if table.isRunning(host) {
            hostedBy[host, default: []].append(root)
        } else {
            change(root) { $0.hostHasExited = true }
        }
    }

    /// Notes that a process has exited, for the sessions it hosts.
    mutating func noteHostExited(_ process: ProcessKey) {
        for root in hostedBy.removeValue(forKey: process) ?? [] {
            change(root) { $0.hostHasExited = true }
        }
    }

    /// Stops following the host of a session that the engine lets go of.
    mutating func leaveHost(of session: AgentSession) {
        guard let host = session.host.process else { return }
        hostedBy[host]?.removeAll { $0 == session.root }
        if hostedBy[host]?.isEmpty == true {
            hostedBy[host] = nil
        }
    }
}
