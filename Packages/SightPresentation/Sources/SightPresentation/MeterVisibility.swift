// SPDX-License-Identifier: Apache-2.0

import SightVitals

/// Whether the menu bar meter can be seen, from what the app is told: the displays sleep, or the person's session is
/// switched out.
///
/// What the app cannot be told this way, such as the item hidden behind others in a full menu bar or turned off in
/// System Settings, counts as seen; whether the status item's window reports it is still to be verified
/// (docs/engineering/views.md §6.3).
public struct MeterVisibility: Sendable, Hashable {
    /// Whether the displays are awake.
    public var screensAreAwake: Bool

    /// Whether the person's session is the active one, not switched out for another user's.
    public var sessionIsActive: Bool

    /// Makes a visibility. By default the meter can be seen, as when the app starts.
    public init(screensAreAwake: Bool = true, sessionIsActive: Bool = true) {
        self.screensAreAwake = screensAreAwake
        self.sessionIsActive = sessionIsActive
    }

    /// Whether someone could see the meter now.
    public var canBeSeen: Bool {
        screensAreAwake && sessionIsActive
    }

    /// What the sampler is told: the meter's sources, CPU, memory and network, watched (read every second) while the
    /// meter can be seen, and nothing watched otherwise.
    public var attention: VitalsAttention {
        attention(alsoWatching: [])
    }

    /// What the sampler is told while something else that can be seen only while the meter can, such as Glance, also
    /// watches its own sources: those and the meter's while the meter can be seen, and nothing otherwise.
    public func attention(alsoWatching sources: Set<MetricSourceID>) -> VitalsAttention {
        canBeSeen ? VitalsAttention(watched: MeterSources.all.union(sources)) : .background
    }
}
