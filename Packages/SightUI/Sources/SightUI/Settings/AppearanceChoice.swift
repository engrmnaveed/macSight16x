// SPDX-License-Identifier: Apache-2.0

/// Whether Sight's windows follow the system's appearance or keep one of their own (E1).
///
/// The raw value is what the choice is kept as in the settings.
public enum AppearanceChoice: String, Sendable, Hashable, CaseIterable {
    /// Light or dark as the system is.
    case system
    /// Always light.
    case light
    /// Always dark.
    case dark
}
