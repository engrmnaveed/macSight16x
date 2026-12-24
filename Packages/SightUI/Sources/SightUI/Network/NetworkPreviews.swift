// SPDX-License-Identifier: Apache-2.0

import SwiftUI

// Previews are for debug builds: previews and tests. A release build has none.
#if DEBUG

    /// The Network section's parts as B9 and F4 draw them, for previews, the frame checks and the reference images.
    @MainActor
    enum NetworkPreviewContent {
        /// A size of the content area: the first window's 972 × 708.
        static let first = WindowLayout.detailSize(window: WindowLayout.firstSize)

        /// The smallest window's content area: 752 × 548.
        static let minimum = WindowLayout.detailSize(window: WindowLayout.minimumSize)

        /// The section in the content area, the part the app passes to the window, drawn whole.
        static func content(
            _ page: NetworkPage?,
            loading: NetworkCardKind? = .byPlace,
            size: CGSize = first,
            showAll: (() -> Void)? = {}
        ) -> some View {
            WindowContentArea {
                NetworkPageView(page: page, loading: loading, showAll: showAll)
            }
            .environment(\.networkPageScrolls, false)
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .clipped()
            .frameProbe("content")
        }

        /// The card alone at a width, as tall as its rows need, for the checks that measure it.
        static func card(_ ledger: NetworkLedger, width: CGFloat) -> some View {
            NetworkLedgerView(ledger)
                .environment(\.networkPageScrolls, false)
                .frame(width: width)
                .background(SightColor.surface0)
        }

        /// The card of a day by program at a width, with these of its rows open.
        static func programs(
            _ programs: NetworkPrograms,
            width: CGFloat,
            open: [NetworkProgramRow] = [],
            fold: NetworkFold? = nil,
            notListed: [String] = []
        ) -> some View {
            NetworkProgramsView(
                programs, fold: fold, notListed: notListed, initiallyOpen: Set(open.map(\.id)), showAll: {}
            )
            .environment(\.networkPageScrolls, false)
            .frame(width: width)
            .background(SightColor.surface0)
        }
    }

    #Preview("B9, light") {
        WindowPreviewFrame(scheme: .light) { NetworkPreviewContent.content(NetworkSamples.day) }
    }

    #Preview("B9, dark") {
        WindowPreviewFrame(scheme: .dark) { NetworkPreviewContent.content(NetworkSamples.day) }
    }

    #Preview("B9, smallest window") {
        WindowPreviewFrame(scheme: .light) {
            NetworkPreviewContent.content(NetworkSamples.day, size: NetworkPreviewContent.minimum)
        }
    }

    #Preview("By program, light") {
        WindowPreviewFrame(scheme: .light) { NetworkPreviewContent.content(NetworkSamples.sampledDay) }
    }

    #Preview("By program, dark") {
        WindowPreviewFrame(scheme: .dark) { NetworkPreviewContent.content(NetworkSamples.sampledDay) }
    }

    #Preview("By program, smallest window, open") {
        WindowPreviewFrame(scheme: .light) {
            NetworkPreviewContent.programs(
                NetworkSamples.programs, width: 704, open: [NetworkSamples.programs.rows[0]]
            )
        }
    }

    #Preview("F4, loading") {
        WindowPreviewFrame(scheme: .light) { NetworkPreviewContent.content(nil) }
    }

    #Preview("By program, loading") {
        WindowPreviewFrame(scheme: .light) { NetworkPreviewContent.content(nil, loading: .byProgram) }
    }

    #Preview("F4, empty") {
        WindowPreviewFrame(scheme: .light) { NetworkPreviewContent.content(.empty(NetworkSamples.empty)) }
    }

    #Preview("F4, empty where something was missed") {
        WindowPreviewFrame(scheme: .light) { NetworkPreviewContent.content(.empty(NetworkSamples.emptyWithGaps)) }
    }

    #Preview("F4, very little") {
        WindowPreviewFrame(scheme: .light) { NetworkPreviewContent.content(NetworkSamples.little) }
    }

    #Preview("F4, offline") {
        WindowPreviewFrame(scheme: .light) { NetworkPreviewContent.content(NetworkSamples.dayOffline) }
    }

#endif
