// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// Glance whole, as its panel shows it: the chrome around the strip with the agents under it, or around a metric's
/// dropdown in their place (A3, A7; docs/engineering/views.md §6.11, §16.2).
///
/// It is as tall as what it shows, up to a limit past which what stands under the strip, or under a dropdown's header,
/// scrolls. The tile that opened a dropdown is remembered, so it takes the focus back when the strip returns. Nothing
/// animates: one gives way to the other at once.
public struct GlanceView<NeedsYou: View>: View {
    private let content: GlanceContent
    private let actors: GlanceActors?
    private let isStatusKnown: Bool
    private let needsYou: NeedsYou?
    private let update: GlanceUpdate?
    private let heightLimit: CGFloat
    private let actions: GlanceActions
    @State private var lastTile: GlanceVitalsTile.Kind?
    @Environment(\.sightDemoNotice) private var demoNotice

    /// Makes the view.
    ///
    /// - Parameters:
    ///   - content: The strip or the dropdown to show.
    ///   - actors: What stands under the strip, or `nil` for nothing.
    ///   - isStatusKnown: Whether the header's sentence is known though the agents still load, as while the hold prompt
    ///     stands. Otherwise the header waits with them.
    ///   - needsYou: What needs the person now (A4), or `nil` for nothing. It stands under the header and above the
    ///     strip, as wide as Glance's content, with a line under it; it brings its own padding and may change its
    ///     height. Opening Glance leaves the focus on the first tile, never in it.
    ///   - update: The line for a newer version of Sight, above the footer, or `nil` for none. A dropdown has none.
    ///   - heightLimit: The tallest Glance may be, rim included: `GlanceWindow.maximumHeight`, or less on a display
    ///     with less room.
    ///   - actions: What its controls do.
    public init(
        _ content: GlanceContent,
        actors: GlanceActors? = nil,
        isStatusKnown: Bool = false,
        needsYou: NeedsYou?,
        update: GlanceUpdate? = nil,
        heightLimit: CGFloat = GlanceWindow.maximumHeight,
        actions: GlanceActions
    ) {
        self.content = content
        self.actors = actors
        self.isStatusKnown = isStatusKnown
        self.needsYou = needsYou
        self.update = update
        self.heightLimit = heightLimit
        self.actions = actions
    }

    public var body: some View {
        let room = heightLimit - 2 * GlanceWindow.rim - (demoNotice == nil ? 0 : SightSize.sizeRowCompact)
        GlanceChrome {
            switch content {
            case let .strip(model):
                GlanceVitalsView(
                    model: model,
                    // The header never contradicts what needs the person: with something there, its sentence is known.
                    waitsForStatus: actors?.isLoading == true && !isStatusKnown && needsYou == nil,
                    tileActions: actions.tileActions(returnsTo: lastTile, remember: { lastTile = $0 }),
                    onOpenApp: actions.openApp,
                    accessory: EmptyView(),
                    needsYou: needsYou,
                    middle: actors.flatMap { GlanceActorsRegion($0, actions: actions.actors) }?.equatable(),
                    update: updateRow
                )
                .environment(\.glanceHeightLimit, room)
            case let .dropdown(dropdown):
                MetricDropdownView(
                    dropdown,
                    onBack: actions.onBack,
                    onOpenSystem: actions.openSystem(from: dropdown)
                )
                .environment(\.dropdownHeightLimit, room)
            }
        }
    }

    private var updateRow: GlanceUpdateRow? {
        guard let update, let open = actions.onOpenUpdate else { return nil }
        return GlanceUpdateRow(update: update, open: open)
    }
}

public extension GlanceView where NeedsYou == EmptyView {
    /// Makes the view with nothing that needs the person.
    init(
        _ content: GlanceContent,
        actors: GlanceActors? = nil,
        isStatusKnown: Bool = false,
        update: GlanceUpdate? = nil,
        heightLimit: CGFloat = GlanceWindow.maximumHeight,
        actions: GlanceActions
    ) {
        self.init(
            content, actors: actors, isStatusKnown: isStatusKnown, needsYou: nil, update: update,
            heightLimit: heightLimit, actions: actions
        )
    }
}
