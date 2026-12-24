// SPDX-License-Identifier: Apache-2.0

/// One row of the menu bar meter, in the order it has until a person changes it (BAR-1, E2).
///
/// The raw value is the name a row is kept under in the settings (docs/engineering/views.md §17.1): a name never
/// changes once a version that writes it is out.
public enum MeterRow: String, Sendable, Hashable, CaseIterable {
    /// The processor.
    case cpu
    /// Memory.
    case memory
    /// The network.
    case network
    /// Agents and bots.
    case agents
}
