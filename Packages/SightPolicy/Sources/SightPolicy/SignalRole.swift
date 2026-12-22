// SPDX-License-Identifier: Apache-2.0

/// What a signal does among the others.
public enum SignalRole: Sendable, Hashable, CaseIterable {
    /// It adds points, and is one of the reasons a connection is held or noted, with a strength.
    case adds
    /// It is context and is "not shown alone" (policy-engine §4): it adds points, and no strength is said of it.
    case context
    /// It lowers the score, so it is no reason to hold anything.
    case lowers
}
