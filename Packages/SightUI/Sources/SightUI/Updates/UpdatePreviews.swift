// SPDX-License-Identifier: Apache-2.0

import SwiftUI

// Previews are for debug builds: previews and tests. A release build has none.
#if DEBUG

    /// The update window's content as the window shows it, for previews, the frame checks and the reference images.
    @MainActor
    enum UpdatePreviewContent {
        /// A page whose buttons do nothing.
        static func window(_ page: UpdateSamples.Page) -> some View {
            UpdateWindowView(page) { _ in }
        }

        /// Pages under one another, as on a sheet.
        static func sheet(_ pages: [UpdateSamples.Page]) -> some View {
            VStack(spacing: SightSpacing.space4) {
                ForEach(pages.indices, id: \.self) { index in
                    window(pages[index])
                }
            }
            .padding(SightSpacing.space4)
            .background(SightColor.surface3)
        }

        /// Glance with the line for a newer version at its foot, on a day on which connections are only sampled, as in
        /// the first release.
        static func glance(_ update: GlanceUpdate) -> some View {
            GlanceView(
                .strip(GlanceSamples.calm), actors: GlanceActorsSamples.sampled, update: update,
                heightLimit: .infinity,
                actions: GlanceActions(
                    tiles: [], onSelectTile: { _ in }, onBack: {}, onToggle: { _ in }, onOpenWindow: { _ in },
                    onOpenUpdate: {}
                )
            )
            .frame(width: GlanceWindow.width)
        }
    }

    #Preview("Glance with a newer version, dark") {
        WindowPreviewFrame(scheme: .dark) { UpdatePreviewContent.glance(UpdateSamples.glance) }
    }

    #Preview("The update window, light") {
        WindowPreviewFrame(scheme: .light) { UpdatePreviewContent.sheet(UpdateSamples.all.map(\.page)) }
    }

    #Preview("The update window, dark") {
        WindowPreviewFrame(scheme: .dark) { UpdatePreviewContent.sheet(UpdateSamples.all.map(\.page)) }
    }

    #Preview("An offer that says much") {
        WindowPreviewFrame(scheme: .light) { UpdatePreviewContent.window(UpdateSamples.offeredWithMuch) }
    }

#endif
