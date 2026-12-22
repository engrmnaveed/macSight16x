// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// Glance whole, as its panel shows it: the chrome around the strip, or around a metric's dropdown in the strip's place
/// (A3 §2, A7; docs/engineering/views.md §6.11).
///
/// It is as tall as what it shows, up to a limit past which a dropdown's middle scrolls. The tile that opened a
/// dropdown is remembered, so it takes the focus back when the strip returns. Nothing animates: one gives way to the
/// other at once.
public struct GlanceView: View {
    private let content: GlanceContent
    private let heightLimit: CGFloat
    private let actions: GlanceActions
    @State private var lastTile: GlanceVitalsTile.Kind?

    /// Makes the view.
    ///
    /// - Parameters:
    ///   - content: The strip or the dropdown to show.
    ///   - heightLimit: The tallest it may be, rim included: `GlanceWindow.maximumHeight`, or less on a display with
    ///     less room.
    ///   - actions: What its controls do.
    public init(
        _ content: GlanceContent,
        heightLimit: CGFloat = GlanceWindow.maximumHeight,
        actions: GlanceActions
    ) {
        self.content = content
        self.heightLimit = heightLimit
        self.actions = actions
    }

    public var body: some View {
        GlanceChrome {
            switch content {
            case let .strip(model):
                GlanceVitalsView(firstRun: model, tileActions: tileActions, onOpenApp: actions.openApp)
            case let .dropdown(dropdown):
                MetricDropdownView(
                    dropdown,
                    onBack: actions.onBack,
                    onOpenSystem: actions.openSystem(from: dropdown)
                )
                .environment(\.dropdownHeightLimit, heightLimit - 2 * GlanceWindow.rim)
            }
        }
    }

    private var tileActions: GlanceTileActions {
        GlanceTileActions(kinds: actions.tiles, returnsTo: lastTile) { tile in
            lastTile = tile
            actions.onSelectTile(tile)
        }
    }
}
