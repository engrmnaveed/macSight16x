// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// The solid content of the Glance popover, vitals regions (A3, A5): header, vitals strip, a middle region if there
/// is one, and a footer if it has a control, with hairlines between them.
///
/// The middle region is the first-run block for now (A5); the actors take its place in M2. A control with nothing to
/// do is not shown (a lead's ruling on M1-10): a callback left out hides its control, and a footer with no control is
/// left out with its line, so no empty band is drawn. `GlanceChrome` draws the glass rim and the corners around it,
/// and the window draws the shadow. Nothing here animates, so Reduce Motion has nothing to turn off.
public struct GlanceVitalsView<Accessory: View, Middle: View>: View {
    private let model: GlanceVitalsModel
    private let accessory: Accessory
    private let middle: Middle?
    private let onSelectTile: (@MainActor (GlanceVitalsTile.Kind) -> Void)?
    private let onPauseAgents: (@MainActor () -> Void)?
    private let onOpenApp: (@MainActor () -> Void)?

    /// Makes the view.
    ///
    /// - Parameters:
    ///   - model: The status, meter and tiles.
    ///   - onSelectTile: Opens a tile's dropdown (M1-12). Without it the tiles are not buttons.
    ///   - onPauseAgents: Pauses agents (M3). Without it there is no "Pause agents".
    ///   - onOpenApp: Opens the main window (M1-13). Without it there is no "Open 16x Sight".
    ///   - accessory: The control at the right of the header (the mode pill, M3).
    ///   - middle: What sits between the strip and the footer.
    public init(
        model: GlanceVitalsModel,
        onSelectTile: (@MainActor (GlanceVitalsTile.Kind) -> Void)? = nil,
        onPauseAgents: (@MainActor () -> Void)? = nil,
        onOpenApp: (@MainActor () -> Void)? = nil,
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
            if let middle {
                HairlineDivider()
                middle
                    .frameProbe("middle")
            }
            if GlanceFooter.hasControl(onPauseAgents: onPauseAgents, onOpenApp: onOpenApp) {
                HairlineDivider()
                GlanceFooter(onPauseAgents: onPauseAgents, onOpenApp: onOpenApp)
                    .frameProbe("footer")
            }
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
        onOpenApp: (@MainActor () -> Void)? = nil,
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
    ///
    /// Without `onTurnOn` the block is left out, since there is nothing it could turn on yet (M2); without
    /// `onOpenApp`, the footer. With neither, as in M1, Glance is the header and the strip.
    init(
        firstRun model: GlanceVitalsModel,
        onSelectTile: (@MainActor (GlanceVitalsTile.Kind) -> Void)? = nil,
        onTurnOn: (@MainActor () -> Void)? = nil,
        onOpenApp: (@MainActor () -> Void)? = nil
    ) {
        self.model = model
        accessory = EmptyView()
        middle = onTurnOn.map { NetworkVisibilityCard(onTurnOn: $0) }
        self.onSelectTile = onSelectTile
        onPauseAgents = nil
        self.onOpenApp = onOpenApp
    }
}
