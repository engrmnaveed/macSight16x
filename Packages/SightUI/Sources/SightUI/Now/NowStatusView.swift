// SPDX-License-Identifier: Apache-2.0

import SwiftUI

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
