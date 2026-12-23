// SPDX-License-Identifier: Apache-2.0

/// The Mac the sample day happens on.
///
/// Only what the hardware decides differs between them: what the battery and power sources tell, and the battery's own
/// temperature. The sample day itself, `DemoScenario`, is not told which Mac it is on, so its actors, connections,
/// amounts and per-process figures are the same on each (docs/engineering/architecture.md §15.1).
public enum DemoMac: Sendable, Hashable, CaseIterable {
    /// The copy guide's: a laptop, on battery.
    case laptop
    /// The same Mac without a battery, on mains power. Glance's fourth tile is then the disk's.
    case withoutBattery
}
