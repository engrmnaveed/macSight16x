// SPDX-License-Identifier: Apache-2.0

/// Names a kind of process provider. Every record keeps the provider it came from.
public enum ProcessProviderID: String, Sendable, Codable, Hashable, CaseIterable {
    /// Lists processes at an interval and watches known ones for children. Needs nothing from Apple.
    case sampling
    /// Fixtures, for demo mode and tests.
    case demo
}
