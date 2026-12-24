// SPDX-License-Identifier: Apache-2.0

import SwiftUI

extension EnvironmentValues {
    /// The tallest Glance's solid content is drawn before what stands between its header and its footer scrolls. With
    /// no limit nothing scrolls, for images, which draw nothing of a scroll view's content.
    @Entry var glanceHeightLimit: CGFloat = .infinity
}

/// The solid content of the Glance popover (A3, A4, A5): the header, what needs the person if anything does, the vitals
/// strip, a middle region if there is one, and a footer if it has a control, with hairlines between them.
///
/// The middle region is the agents and what else is online (A3), or the first-run block (A5). A control with nothing to
/// do is not shown (a lead's ruling on M1-10): a callback left out hides its control, and a footer with no control is
/// left out with its line, so no empty band is drawn. `GlanceChrome` draws the glass rim and the corners around it,
/// and the window draws the shadow. Nothing here animates, so Reduce Motion has nothing to turn off.
///
/// Past the height limit everything between the header and the footer scrolls, and those two stay (A4).
public struct GlanceVitalsView<Accessory: View, NeedsYou: View, Middle: View>: View {
    private let model: GlanceVitalsModel
    private let waitsForStatus: Bool
    private let accessory: Accessory
    private let needsYou: NeedsYou?
    private let middle: Middle?
    private let tileActions: GlanceTileActions?
    private let onPauseAgents: (@MainActor () -> Void)?
    private let onOpenApp: (@MainActor () -> Void)?

    @Environment(\.glanceHeightLimit) private var heightLimit

    /// Makes the view.
    ///
    /// - Parameters:
    ///   - model: The status, meter and tiles.
    ///   - waitsForStatus: Whether the status is not known yet, so that a skeleton stands in its place.
    ///   - tileActions: Which tiles open a dropdown, and what opens it (M1-12). Without it no tile is a button.
    ///   - onPauseAgents: Pauses agents (M3). Without it there is no "Pause agents".
    ///   - onOpenApp: Opens the main window (M1-13). Without it there is no "Open 16x Sight".
    ///   - accessory: The control at the right of the header (the mode pill, M3).
    ///   - needsYou: What needs the person now, under the header (A4), or `nil` for nothing, which leaves no trace.
    ///   - middle: What sits between the strip and the footer, or `nil` for nothing.
    init(
        model: GlanceVitalsModel,
        waitsForStatus: Bool = false,
        tileActions: GlanceTileActions? = nil,
        onPauseAgents: (@MainActor () -> Void)? = nil,
        onOpenApp: (@MainActor () -> Void)? = nil,
        accessory: Accessory,
        needsYou: NeedsYou?,
        middle: Middle?
    ) {
        self.model = model
        self.waitsForStatus = waitsForStatus
        self.accessory = accessory
        self.needsYou = needsYou
        self.middle = middle
        self.tileActions = tileActions
        self.onPauseAgents = onPauseAgents
        self.onOpenApp = onOpenApp
    }

    public var body: some View {
        VStack(spacing: 0) {
            GlanceHeader(status: waitsForStatus ? nil : model.status, meter: model.meter) { accessory }
                .frameProbe("header")
            HairlineDivider()
            ScrollsPastLimit(limit: scrollLimit) {
                VStack(spacing: 0) {
                    if let needsYou {
                        needsYou
                            .frameProbe("needsYou")
                        HairlineDivider()
                    }
                    GlanceVitalsStrip(tiles: model.tiles, window: model.window, actions: tileActions)
                        .frameProbe("strip")
                    if let middle {
                        HairlineDivider()
                        middle
                            .frameProbe("middle")
                    }
                }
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

    /// The most that what stands between the header and the footer may take: the limit less those two and the lines
    /// beside them.
    private var scrollLimit: CGFloat? {
        guard heightLimit.isFinite else { return nil }
        let hasFooter = GlanceFooter.hasControl(onPauseAgents: onPauseAgents, onOpenApp: onOpenApp)
        let footer = hasFooter ? GlanceLayout.footerHeight + HairlineDivider.width : 0
        return max(heightLimit - GlanceLayout.headerHeight - HairlineDivider.width - footer, 0)
    }
}

public extension GlanceVitalsView where NeedsYou == EmptyView, Middle == EmptyView {
    /// Makes the view with nothing between the strip and the footer: header, strip and footer meet.
    init(
        model: GlanceVitalsModel,
        tileActions: GlanceTileActions? = nil,
        onPauseAgents: (@MainActor () -> Void)? = nil,
        onOpenApp: (@MainActor () -> Void)? = nil,
        @ViewBuilder accessory: () -> Accessory
    ) {
        self.init(
            model: model,
            tileActions: tileActions,
            onPauseAgents: onPauseAgents,
            onOpenApp: onOpenApp,
            accessory: accessory(),
            needsYou: nil,
            middle: nil
        )
    }
}

public extension GlanceVitalsView where Accessory == EmptyView, NeedsYou == EmptyView, Middle == NetworkVisibilityCard {
    /// Glance before network visibility is on (A5): no control in the header, the block that offers network
    /// visibility in the middle, and only "Open 16x Sight" in the footer.
    ///
    /// Without `onTurnOn` the block is left out, since there is nothing it could turn on yet (M2); without
    /// `onOpenApp`, the footer. With neither, as in M1, Glance is the header and the strip.
    init(
        firstRun model: GlanceVitalsModel,
        tileActions: GlanceTileActions? = nil,
        onTurnOn: (@MainActor () -> Void)? = nil,
        onOpenApp: (@MainActor () -> Void)? = nil
    ) {
        self.init(
            model: model,
            tileActions: tileActions,
            onOpenApp: onOpenApp,
            accessory: EmptyView(),
            needsYou: nil,
            middle: onTurnOn.map { NetworkVisibilityCard(onTurnOn: $0) }
        )
    }
}
