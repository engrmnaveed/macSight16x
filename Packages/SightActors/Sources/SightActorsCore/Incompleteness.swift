// SPDX-License-Identifier: Apache-2.0

/// Why an answer is `incomplete`.
public enum Incompleteness: Sendable, Hashable {
    /// The walk stopped before it reached `launchd`, so a missing ancestor might have been an agent.
    case walkStopped(WalkEnd)

    /// The chain reached `launchd`, but the provider did not report that the process is responsible for
    /// itself, so it may have been detached from another process before anyone saw it.
    case mayHaveBeenDetached(Responsibility)
}
