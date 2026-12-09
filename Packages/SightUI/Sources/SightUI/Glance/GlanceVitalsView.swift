// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// The solid content of the Glance popover, vitals regions (A3, A5): header, vitals strip, a middle region if there
/// is one, footer, with hairlines between them.
///
/// The middle region is the first-run block for now (A5); the actors take its place in M2. The window around it
/// draws the glass rim, the corner radius and the shadow (M1-10). Nothing here animates, so Reduce Motion has
/// nothing to turn off.
public struct GlanceVitalsView<Accessory: View, Middle: View>: View {
    private let model: GlanceVitalsModel
    private let accessory: Accessory
    private let middle: Middle?
    private let onSelectTile: (@MainActor (GlanceVitalsTile.Kind) -> Void)?
    private let onPauseAgents: (@MainActor () -> Void)?
    private let onOpenApp: @MainActor () -> Void

    /// Makes the view.
    ///
    /// - Parameters:
    ///   - model: The status, meter and tiles.
    ///   - onSelectTile: Opens a tile's dropdown (M1-12). Without it the tiles are not buttons.
    ///   - onPauseAgents: Pauses agents (M3). Without it the footer has only "Open 16x Sight".
    ///   - onOpenApp: Opens the main window.
    ///   - accessory: The control at the right of the header (the mode pill, M3).
    ///   - middle: What sits between the strip and the footer.
    public init(
        model: GlanceVitalsModel,
        onSelectTile: (@MainActor (GlanceVitalsTile.Kind) -> Void)? = nil,
        onPauseAgents: (@MainActor () -> Void)? = nil,
        onOpenApp: @escaping @MainActor () -> Void,
        @ViewBuilder accessory: () -> Accessory,
        @ViewBuilder middle: () -> Middle
    ) {
        self.model = model
        self.accessory = accessory()
        self.middle = middle()
        self.onSelectTile = onSelectTile
        self.onPauseAgents = onPauseAgents
        self.onOpenApp = onOpenApp
    }

    public var body: some View {
        VStack(spacing: 0) {
            GlanceHeader(status: model.status, meter: model.meter) { accessory }
                .frameProbe("header")
            HairlineDivider()
            GlanceVitalsStrip(tiles: model.tiles, window: model.window, onSelect: onSelectTile)
                .frameProbe("strip")
            HairlineDivider()
            if let middle {
                middle
                    .frameProbe("middle")
                HairlineDivider()
            }
            GlanceFooter(onPauseAgents: onPauseAgents, onOpenApp: onOpenApp)
                .frameProbe("footer")
        }
        .frame(maxWidth: .infinity)
        .background(SightColor.surface0)
    }
}

public extension GlanceVitalsView where Middle == EmptyView {
    /// Makes the view with nothing between the strip and the footer: header, strip and footer meet (A3's vitals
    /// regions before the actors arrive, M2).
    init(
        model: GlanceVitalsModel,
        onSelectTile: (@MainActor (GlanceVitalsTile.Kind) -> Void)? = nil,
        onPauseAgents: (@MainActor () -> Void)? = nil,
        onOpenApp: @escaping @MainActor () -> Void,
        @ViewBuilder accessory: () -> Accessory
    ) {
        self.model = model
        self.accessory = accessory()
        middle = nil
        self.onSelectTile = onSelectTile
        self.onPauseAgents = onPauseAgents
        self.onOpenApp = onOpenApp
    }
}

public extension GlanceVitalsView where Accessory == EmptyView, Middle == NetworkVisibilityCard {
    /// Glance before network visibility is on (A5): no control in the header, the block that offers network
    /// visibility in the middle, and only "Open 16x Sight" in the footer.
    init(
        firstRun model: GlanceVitalsModel,
        onSelectTile: (@MainActor (GlanceVitalsTile.Kind) -> Void)? = nil,
        onTurnOn: @escaping @MainActor () -> Void,
        onOpenApp: @escaping @MainActor () -> Void
    ) {
        self.init(
            model: model,
            onSelectTile: onSelectTile,
            onOpenApp: onOpenApp,
            accessory: { EmptyView() },
            middle: { NetworkVisibilityCard(onTurnOn: onTurnOn) }
        )
    }
}
