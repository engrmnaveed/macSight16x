// SPDX-License-Identifier: Apache-2.0

/// Names a kind of connection provider. Every record keeps the provider it came from.
public enum ConnectionProviderID: String, Sendable, Codable, Hashable, CaseIterable {
    /// Looks at the person's own processes at an interval. Needs nothing from Apple.
    case sampling
    /// The app-side client of the content filter system extension.
    case contentFilter
    /// Fixtures, for demo mode and tests.
    case demo
}
