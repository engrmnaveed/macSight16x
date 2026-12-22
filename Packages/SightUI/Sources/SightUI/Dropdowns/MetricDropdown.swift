// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// One metric's dropdown content (A7), as the caller passes it when a vitals tile is chosen: one for each metric a tile
/// can show. Sensors (A7f) wait for their source (M1-07).
public enum MetricDropdown: Sendable, Codable, Hashable {
    /// A7a.
    case cpu(CPUDropdown)
    /// A7b.
    case memory(MemoryDropdown)
    /// A7c.
    case network(NetworkDropdown)
    /// A7d.
    case disk(DiskDropdown)
    /// A7e.
    case battery(BatteryDropdown)
}

/// A metric's dropdown, whichever it is.
///
/// In Glance the caller swaps the popover's content for this view when a tile is chosen, and passes `onBack` to swap
/// it back. No frame draws that swap or its back button (docs/engineering/views.md §6).
public struct MetricDropdownView: View {
    private let dropdown: MetricDropdown
    private let onBack: (@MainActor () -> Void)?
    private let onOpenSystem: (@MainActor () -> Void)?

    /// Makes the view. Without `onBack` there is no back button; without `onOpenSystem` there is no footer.
    public init(
        _ dropdown: MetricDropdown,
        onBack: (@MainActor () -> Void)? = nil,
        onOpenSystem: (@MainActor () -> Void)? = nil
    ) {
        self.dropdown = dropdown
        self.onBack = onBack
        self.onOpenSystem = onOpenSystem
    }

    public var body: some View {
        switch dropdown {
        case let .cpu(model):
            CPUDropdownView(model, onBack: onBack, onOpenSystem: onOpenSystem)
        case let .memory(model):
            MemoryDropdownView(model, onBack: onBack, onOpenSystem: onOpenSystem)
        case let .network(model):
            NetworkDropdownView(model, onBack: onBack, onOpenSystem: onOpenSystem)
        case let .disk(model):
            DiskDropdownView(model, onBack: onBack, onOpenSystem: onOpenSystem)
        case let .battery(model):
            BatteryDropdownView(model, onBack: onBack, onOpenSystem: onOpenSystem)
        }
    }
}
