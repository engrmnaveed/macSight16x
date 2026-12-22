// SPDX-License-Identifier: Apache-2.0

import SightCore

/// The identifier of an actor's registry entry, such as `claude-code`: the only way a recording names an actor.
///
/// It comes from the registry, never from a process. A program chooses the name it shows, so no name is ever one of
/// these, even when it reads the same.
public struct CaptureActorID: Sendable, Hashable {
    /// The most bytes an identifier has, as in the registry (actors-and-agents.md §3).
    static let byteLimit = 64

    /// 1 to 64 of `a` to `z`, `0` to `9` and `-`.
    public let text: String

    /// Reads an identifier, or gives `nil` for text no registry entry can have as one.
    public init?(_ text: String) {
        guard DataFileText.isKey(text, maximumBytes: Self.byteLimit) else { return nil }
        self.text = text
    }
}
