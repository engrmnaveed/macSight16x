// SPDX-License-Identifier: Apache-2.0

import SightCore
import SwiftUI

/// The Activity section's content (B3, F2; views.md §13.5): the timeline at 1×, or the Unavailable state while Sight
/// has no source of connections. Until the feed's first page, a moment after the window opens or the section is
/// shown, and at 4× and 16×, which later pieces build (P7, P9), it is the empty content area, which says nothing. The
/// depth comes from `\.sightDepth`; lines worded at another depth than the one shown are never drawn, so a depth
/// change shows the empty area for the moment the feed takes to word the lines again.
public struct ActivitySectionView: View {
    private let page: ActivityPage?

    @Environment(\.sightDepth) private var depth

    /// Makes the section's content from the feed's page, or `nil` before its first.
    public init(page: ActivityPage?) {
        self.page = page
    }

    public var body: some View {
        switch page {
        case .unavailable:
            ActivityUnavailableView()
        case let .timeline(timeline) where depth == .glance && timeline.depth == .glance && !timeline.lines.isEmpty:
            ActivityTimelineView(timeline)
        case .timeline, nil:
            SectionPlaceholder()
        }
    }
}

/// F2's Unavailable state while Sight has no source of connections (the lead's ruling D8 on M2-11): one sentence in
/// `body`, `ink`, on a `surface-2` banner with `radius-md` corners (`.banner`), at the top of the content, with no
/// button, since there is nothing to turn on yet.
struct ActivityUnavailableView: View {
    var body: some View {
        Text(verbatim: ActivityText.connectionsNotVisible)
            .sightType(.body)
            .foregroundStyle(SightColor.ink)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(SystemLayout.noticePadding)
            .frame(maxWidth: .infinity, minHeight: SystemLayout.noticeHeight, alignment: .leading)
            .background(
                SightColor.surface2,
                in: RoundedRectangle(cornerRadius: SightRadius.radiusMd, style: .continuous)
            )
            .frameProbe("banner")
            .padding(WindowLayout.contentInsets)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
