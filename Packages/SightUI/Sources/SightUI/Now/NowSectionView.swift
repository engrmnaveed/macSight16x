// SPDX-License-Identifier: Apache-2.0

import SightCore
import SwiftUI

extension EnvironmentValues {
    /// Whether the Now page scrolls when it is taller than its room. Previews and frame checks set `false` to draw
    /// every part at once, since a `ScrollView` does not render into an image (views.md §5.1).
    @Entry var nowScrolls = true
}

/// The Now section's content (B1; docs/engineering/views.md §16.4): the status in large type, the agents and bots that
/// run beside the newest lines of Activity, and a tile for each vital along the bottom.
///
/// It takes plain values and callbacks, reads no provider, no clock and no store, and words nothing. It asks nobody for
/// a newer page: what feeds it has the one clock (§16.5). The vitals change each second and the rest seldom does, so
/// what is between the status and the vitals is built again only when it changes. A page taller than its room scrolls
/// whole; one that is not keeps the vitals at the bottom. Nothing animates, so Reduce Motion has nothing to turn off.
public struct NowSectionView: View {
    private let page: NowPage
    private let tiles: [GlanceVitalsTile]
    private let window: DateInterval
    private let actions: NowActions

    @Environment(\.nowScrolls) private var scrolls

    /// Makes the section's content.
    ///
    /// - Parameters:
    ///   - page: The status, and what stands under it.
    ///   - tiles: The vitals, left to right. Only the first four are drawn, and with none there is no row for them.
    ///   - window: The stretch of time that each tile's line covers.
    ///   - actions: What the link to Activity and the button to Agents do.
    public init(
        page: NowPage,
        tiles: [GlanceVitalsTile],
        window: DateInterval,
        actions: NowActions = NowActions()
    ) {
        self.page = page
        self.tiles = Array(tiles.prefix(GlanceVitalsModel.maximumTiles))
        self.window = window
        self.actions = actions
    }

    public var body: some View {
        if scrolls {
            GeometryReader { room in
                ScrollView(.vertical) {
                    content
                        .frame(minHeight: room.size.height, alignment: .top)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        } else {
            content
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 0) {
            NowStatusView(status: page.status)
            if let region = NowRegion(page.content, actions: actions) {
                region
                    .equatable()
                    .padding(.top, NowLayout.gap)
                    .frameProbe("region")
            }
            Spacer(minLength: NowLayout.gap)
            if !tiles.isEmpty {
                NowVitalsView(tiles: tiles, window: window)
            }
        }
        .padding(WindowLayout.contentInsets)
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}
