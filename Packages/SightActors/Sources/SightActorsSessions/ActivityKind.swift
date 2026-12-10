// SPDX-License-Identifier: Apache-2.0

/// A kind of activity that counts as evidence a session is not idle.
public enum ActivityKind: String, Sendable, Hashable, Codable, CaseIterable {
    /// A process of the session started, replaced its program or exited. An agent that waits on a model starts nothing,
    /// so quiet of this kind alone says nothing about waiting.
    case process

    /// A connection of a process of the session opened or closed, or its bytes moved where bytes are covered. An open
    /// connection with nothing moving is not activity.
    case connection

    /// A process of the session used the processor (planned: M2-15).
    case cpu

    /// Whether quiet of this kind can tell a working agent from a waiting one. Idle is claimed only when some kind
    /// that does is covered.
    public var tellsWorkingFromWaiting: Bool {
        switch self {
        case .process: false
        case .connection, .cpu: true
        }
    }
}
