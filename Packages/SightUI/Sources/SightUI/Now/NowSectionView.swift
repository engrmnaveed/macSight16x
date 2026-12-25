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
/// It takes plain values and callbacks, reads no provider, no clock and no store, and words nothing. The vitals change
/// each second and the rest seldom does, so what is between the status and the vitals is built again only when it
/// changes. A page taller than its room scrolls whole; one that is not keeps the vitals at the bottom. Nothing
/// animates, so Reduce Motion has nothing to turn off.
public struct NowSectionView: View {
    private let page: NowPage
    private let tiles: [GlanceVitalsTile]
    private let window: DateInterval
    private let actions: NowActions
    private let onRefresh: (@MainActor () -> Void)?

    @Environment(\.nowScrolls) private var scrolls

    /// How often the section asks for a newer page while it is shown: once a minute, as the other sections do.
    static let refreshInterval = Duration.seconds(60)

    /// Makes the section's content.
    ///
    /// - Parameters:
    ///   - page: The status, and what stands under it.
    ///   - tiles: The vitals, left to right. Only the first four are drawn, and with none there is no row for them.
    ///   - window: The stretch of time that each tile's line covers.
    ///   - actions: What the link to Activity and the button to Agents do.
    ///   - onRefresh: Called once a minute while the section is shown, so that its times move on. The app passes it
    ///     only while the section can be seen.
    public init(
        page: NowPage,
        tiles: [GlanceVitalsTile],
        window: DateInterval,
        actions: NowActions = NowActions(),
        onRefresh: (@MainActor () -> Void)? = nil
    ) {
        self.page = page
        self.tiles = Array(tiles.prefix(GlanceVitalsModel.maximumTiles))
        self.window = window
        self.actions = actions
        self.onRefresh = onRefresh
    }

    public var body: some View {
        Group {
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
        .task(id: onRefresh != nil) {
            guard let onRefresh else { return }
            await SystemRefresh.every(Self.refreshInterval, perform: onRefresh)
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

/// The status at the top of the Now page (B1): the sentence in `display` and `ink`, and its second line in `body` and
/// `ink-2`, both as given and never cut. While it is not known yet two blocks stand in its place. One heading for
/// VoiceOver.
struct NowStatusView: View {
    let status: GlanceStatus?

    var body: some View {
        VStack(alignment: .leading, spacing: NowLayout.statusGap) {
            if let status {
                Text(verbatim: status.sentence)
                    .sightType(.display)
                    .foregroundStyle(SightColor.ink)
                    .agentsWrapped()
                    .frameProbe("status.sentence")
                if let detail = status.detail {
                    Text(verbatim: detail)
                        .sightType(.body)
                        .foregroundStyle(SightColor.ink2)
                        .agentsWrapped()
                        .frameProbe("status.detail")
                }
            } else {
                block(NowLayout.statusBlock, line: TypeStyle.display.lineHeight)
                    .frameProbe("skeleton.status")
                block(NowLayout.statusDetailBlock, line: TypeStyle.body.lineHeight)
                    .frameProbe("skeleton.detail")
            }
        }
        .padding(.top, NowLayout.statusTop)
        .modifier(NowStatusSpoken(status: status))
        .frameProbe("status")
    }

    private func block(_ size: CGSize, line: CGFloat) -> some View {
        AgentsSkeletonBlock(width: size.width, height: size.height)
            .frame(height: line)
    }
}

/// How the status is heard: its two lines as one heading, or "Loading status" while it is not known yet.
private struct NowStatusSpoken: ViewModifier {
    let status: GlanceStatus?

    func body(content: Content) -> some View {
        if status == nil {
            content
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(GlanceText.loadingStatus)
        } else {
            content
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
        }
    }
}
