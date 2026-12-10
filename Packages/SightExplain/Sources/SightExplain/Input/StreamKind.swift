// SPDX-License-Identifier: Apache-2.0

/// A stream of records Sight reads: the two provider seams of architecture §16.
public enum StreamKind: Sendable, Hashable, CaseIterable {
    /// Connections, from the connection provider.
    case connections
    /// Processes, from the process provider.
    case processes
}
