// SPDX-License-Identifier: Apache-2.0

/// What a scope does with a destination outside it: "On something new" (policy-engine §3).
public enum OnNew: String, Sendable, Codable, Hashable, CaseIterable {
    /// The signals' score decides, and the verdict is at least Note.
    case scored
    /// Note it when it is new for the actor.
    case note
    /// Hold it.
    case hold
    /// Stop it.
    case stop
}
