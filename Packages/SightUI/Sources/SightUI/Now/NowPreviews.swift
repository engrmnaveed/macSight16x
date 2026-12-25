// SPDX-License-Identifier: Apache-2.0

import SwiftUI

// Sample data and previews are for debug builds: previews and tests. A release build has neither.
#if DEBUG

    /// The Now page in the window's content area, for previews, the frame checks and the reference images.
    @MainActor
    enum NowPreviewContent {
        /// One thing the page shows, in a content area of a size, with a row under the pointer or none.
        @MainActor
        struct Shot {
            var page: NowPage
            var size = first
            var tiles = GlanceSamples.tiles
            var pointed: String?
        }

        /// The content area of the first window, 972 × 708, and of the smallest, 752 × 548.
        static let first = WindowLayout.detailSize(window: WindowLayout.firstSize)
        static let minimum = WindowLayout.detailSize(window: WindowLayout.minimumSize)

        static let shots: [String: Shot] = [
            "now-b1": Shot(page: NowSamples.calm),
            "now-b1-contrast": Shot(page: NowSamples.calm),
            "now-b1-minimum": Shot(page: NowSamples.calm, size: minimum),
            "now-first-look": Shot(page: NowSamples.firstLook),
            "now-first-look-minimum": Shot(page: NowSamples.firstLook, size: minimum),
            "now-loading": Shot(page: NowSamples.loading),
            "now-empty": Shot(page: NowSamples.empty),
            "now-unavailable": Shot(page: NowSamples.unavailable),
            "now-no-agents": Shot(page: NowSamples.noAgents),
            "now-no-lines": Shot(page: NowSamples.noLines),
            "now-offline": Shot(page: NowSamples.offline, tiles: GlanceSamples.offlineTiles),
            "now-much": Shot(page: NowSamples.veryMuch),
            "now-much-pointed": Shot(page: NowSamples.veryMuch, pointed: "more"),
            "now-sampled": Shot(page: NowSamples.sampled),
            "now-sampled-minimum": Shot(page: NowSamples.sampled, size: minimum),
            "now-behind": Shot(page: NowSamples.behind),
        ]

        /// Controls that do nothing, all of them there.
        static let everything = NowActions(openActivity: {}, openAgents: {})

        /// The minute before 10:02.
        static let window = GlanceSamples.calm.window

        static func section(_ shot: Shot, actions: NowActions = everything) -> NowSectionView {
            NowSectionView(page: shot.page, tiles: shot.tiles, window: window, actions: actions)
        }

        /// The section in the content area, the part the app passes to the window, drawn whole.
        static func content(_ shot: Shot, actions: NowActions = everything) -> some View {
            WindowContentArea { section(shot, actions: actions) }
                .environment(\.nowScrolls, false)
                .environment(\.rowUnderPointer, shot.pointed)
                .frame(width: shot.size.width, height: shot.size.height, alignment: .topLeading)
                .clipped()
                .frameProbe("content")
        }

        /// The section at its own height in a content area of a width: how tall what it shows is.
        static func whole(_ shot: Shot, actions: NowActions = everything) -> some View {
            section(shot, actions: actions)
                .environment(\.nowScrolls, false)
                .frame(width: shot.size.width)
                .fixedSize(horizontal: false, vertical: true)
                .background(SightColor.surface0)
                .frameProbe("content")
        }
    }

    #Preview("B1 Now · light") {
        WindowPreviewFrame(scheme: .light) {
            NowPreviewContent.content(NowPreviewContent.Shot(page: NowSamples.calm))
        }
    }

    #Preview("B1 Now · dark") {
        WindowPreviewFrame(scheme: .dark) {
            NowPreviewContent.content(NowPreviewContent.Shot(page: NowSamples.calm))
        }
    }

    #Preview("Now, smallest window · light") {
        WindowPreviewFrame(scheme: .light) {
            NowPreviewContent.content(
                NowPreviewContent.Shot(page: NowSamples.firstLook, size: NowPreviewContent.minimum)
            )
        }
    }

    #Preview("Now, a day of looks · dark") {
        WindowPreviewFrame(scheme: .dark) {
            NowPreviewContent.content(NowPreviewContent.Shot(page: NowSamples.sampled))
        }
    }

    #Preview("Now, loading · light") {
        WindowPreviewFrame(scheme: .light) {
            NowPreviewContent.content(NowPreviewContent.Shot(page: NowSamples.loading))
        }
    }
#endif
