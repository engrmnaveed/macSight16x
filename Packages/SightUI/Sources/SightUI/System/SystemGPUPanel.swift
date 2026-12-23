// SPDX-License-Identifier: Apache-2.0

import SightCore

/// The GPU panel (B16): how much of the time the GPU was in use, with its history.
///
/// The figure comes from a key macOS does not document, so a GPU that cannot be read has no panel, unlike the panels
/// of documented sources. The frame's list of the apps that use the GPU most has no source yet.
public struct SystemGPUPanel: Sendable, Codable, Hashable {
    /// The share of time the GPU was in use (`gpu.usage`): the value, and a neutral line.
    public let usage: SystemMetricLine

    /// Makes the panel.
    public init(usage: SystemMetricLine) {
        self.usage = usage
    }

    /// Whether the panel has something to draw.
    var isDrawn: Bool {
        !usage.now.isUnavailable
    }
}
