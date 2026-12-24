// SPDX-License-Identifier: Apache-2.0

/// Why this copy can't take a newer version that is out. `UpdateText.outOfReach(_:_:over:)` has the line for each.
public enum UpdateObstacle: Sendable, Hashable, Codable {
    /// It needs a newer macOS: this one or a later one, where the list of versions says which.
    case needsNewerMacOS(from: UpdateMacOS?)
    /// It does not run on a macOS as new as this Mac's: this one is the last, where the list says which.
    case needsOlderMacOS(upTo: UpdateMacOS?)
    /// It needs a Mac with Apple silicon.
    case needsAppleSilicon
    /// The updater did not offer it, and nothing says why.
    case notSaid
}
