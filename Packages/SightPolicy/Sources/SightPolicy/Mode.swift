// SPDX-License-Identifier: Apache-2.0

/// How strictly Sight holds actors to their scopes (SCP-1, policy-engine §2).
public enum Mode: String, Sendable, Codable, Hashable, CaseIterable {
    /// Sight watches and learns, and works out what Guard would have done.
    case watch
    /// Agents stay within their scopes; anything unusual is noted or held.
    case `guard`
    /// Only what scopes allow gets through.
    case lockdown
}
