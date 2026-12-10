// SPDX-License-Identifier: Apache-2.0

import SightCore
import SwiftUI

// Previews are for debug builds: previews and tests. A release build has none.
#if DEBUG

    /// The CPU detail as the window gives it room, for previews and the frame checks: in the content area under the
    /// toolbar, at the depth asked, every setting a render reads fixed, and drawn whole because a scrolled region does
    /// not render into an image.
    @MainActor
    enum CPUDetailPreviewContent {
        /// The first window's content area (972 × 708) and the smallest's (752 × 548).
        static let first = SystemPreviewContent.first
        static let minimum = SystemPreviewContent.minimum

        /// The detail in the window's content area at a size, the part the app passes to the window as a section's
        /// content. At 1× and 4× it fits the first window without scrolling.
        static func content(
            _ detail: CPUDetail,
            depth: Depth,
            size: CGSize = first,
            open: Set<ProcessList.RowID> = []
        ) -> some View {
            WindowContentArea {
                CPUDetailView(detail, open: open, onBack: {})
            }
            .environment(\.sightDepth, depth)
            .environment(\.systemOverviewScrolls, false)
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .clipped()
            .frameProbe("content")
        }

        /// The detail at its own height at a width, to see how tall it is where the window would scroll.
        static func whole(
            _ detail: CPUDetail,
            depth: Depth,
            width: CGFloat = first.width,
            open: Set<ProcessList.RowID> = []
        ) -> some View {
            CPUDetailView(detail, open: open, onBack: {})
                .environment(\.sightDepth, depth)
                .environment(\.systemOverviewScrolls, false)
                .frame(width: width, alignment: .topLeading)
                .background(SightColor.surface0)
                .frameProbe("content")
        }

        /// B17 over a range at a depth. At 1× and 4× it is the window's content area at a size; at 16× the first app is
        /// open, to show the pid on its process rows, and it is drawn as tall as it is, since the window would scroll.
        @ViewBuilder
        static func detail(_ range: ChartRange = .lastHour, depth: Depth, size: CGSize = first) -> some View {
            if depth == .inspect {
                whole(
                    CPUDetailSamples.detail(range),
                    depth: depth,
                    width: size.width,
                    open: [SystemSamples.app("Claude Code")]
                )
            } else {
                content(CPUDetailSamples.detail(range), depth: depth, size: size)
            }
        }

        /// F7's states that apply to the CPU detail, drawn as tall as they are at the first window's width. The
        /// network is not part of the page, so there is no offline state. "Very much" is at 16×, with its apps open.
        static func state(_ state: State) -> some View {
            whole(
                state.detail,
                depth: state == .veryMuch ? .inspect : .detail,
                width: first.width,
                open: state == .veryMuch ? SystemSamples.tableOpen : []
            )
        }

        /// F7's states.
        enum State: String, CaseIterable {
            case empty, loading, unavailable
            case veryLittle = "very-little"
            case veryMuch = "very-much"

            var detail: CPUDetail {
                switch self {
                case .empty: CPUDetailSamples.collecting
                case .loading: CPUDetailSamples.loading
                case .unavailable: CPUDetailSamples.unavailable
                case .veryLittle: CPUDetailSamples.veryLittle
                case .veryMuch: CPUDetailSamples.veryMuch
                }
            }
        }
    }

    #Preview("B17 CPU detail, 1× · light") {
        WindowPreviewFrame(scheme: .light) { CPUDetailPreviewContent.detail(depth: .glance) }
    }

    #Preview("B17 CPU detail, 1× · dark") {
        WindowPreviewFrame(scheme: .dark) { CPUDetailPreviewContent.detail(depth: .glance) }
    }

    #Preview("B17 CPU detail, 4× · light") {
        WindowPreviewFrame(scheme: .light) { CPUDetailPreviewContent.detail(depth: .detail) }
    }

    #Preview("B17 CPU detail, 4× · dark") {
        WindowPreviewFrame(scheme: .dark) { CPUDetailPreviewContent.detail(depth: .detail) }
    }

    #Preview("B17 CPU detail, 16× · light") {
        WindowPreviewFrame(scheme: .light) { CPUDetailPreviewContent.detail(depth: .inspect) }
    }

    #Preview("B17 CPU detail, 16× · dark") {
        WindowPreviewFrame(scheme: .dark) { CPUDetailPreviewContent.detail(depth: .inspect) }
    }

    #Preview("B17 CPU detail, smallest window, 4× · light") {
        WindowPreviewFrame(scheme: .light) {
            CPUDetailPreviewContent.detail(depth: .detail, size: CPUDetailPreviewContent.minimum)
        }
    }

    #Preview("B17 CPU detail, smallest window, 4× · dark") {
        WindowPreviewFrame(scheme: .dark) {
            CPUDetailPreviewContent.detail(depth: .detail, size: CPUDetailPreviewContent.minimum)
        }
    }

    #Preview("B17 CPU detail, 7 days with a break, 4× · dark") {
        WindowPreviewFrame(scheme: .dark) { CPUDetailPreviewContent.detail(.last7Days, depth: .detail) }
    }

    #Preview("B17 CPU detail, 24 hours, 1× · light") {
        WindowPreviewFrame(scheme: .light) { CPUDetailPreviewContent.detail(.last24Hours, depth: .glance) }
    }

    #Preview("B17 CPU detail, Increase Contrast, 4× · light") {
        WindowPreviewFrame(scheme: .light, increasedContrast: true) {
            CPUDetailPreviewContent.detail(depth: .detail)
        }
    }

    #Preview("B17 CPU detail, Increase Contrast, 4× · dark") {
        WindowPreviewFrame(scheme: .dark, increasedContrast: true) {
            CPUDetailPreviewContent.detail(depth: .detail)
        }
    }

    #Preview("B17 CPU detail, empty · light") {
        WindowPreviewFrame(scheme: .light) { CPUDetailPreviewContent.state(.empty) }
    }

    #Preview("B17 CPU detail, loading · light") {
        WindowPreviewFrame(scheme: .light) { CPUDetailPreviewContent.state(.loading) }
    }

    #Preview("B17 CPU detail, unavailable · light") {
        WindowPreviewFrame(scheme: .light) { CPUDetailPreviewContent.state(.unavailable) }
    }

    #Preview("B17 CPU detail, very little · light") {
        WindowPreviewFrame(scheme: .light) { CPUDetailPreviewContent.state(.veryLittle) }
    }

    #Preview("B17 CPU detail, very much · light") {
        WindowPreviewFrame(scheme: .light) { CPUDetailPreviewContent.state(.veryMuch) }
    }

    #Preview("B17 CPU detail, empty · dark") {
        WindowPreviewFrame(scheme: .dark) { CPUDetailPreviewContent.state(.empty) }
    }

    #Preview("B17 CPU detail, loading · dark") {
        WindowPreviewFrame(scheme: .dark) { CPUDetailPreviewContent.state(.loading) }
    }

    #Preview("B17 CPU detail, unavailable · dark") {
        WindowPreviewFrame(scheme: .dark) { CPUDetailPreviewContent.state(.unavailable) }
    }

    #Preview("B17 CPU detail, very little · dark") {
        WindowPreviewFrame(scheme: .dark) { CPUDetailPreviewContent.state(.veryLittle) }
    }

    #Preview("B17 CPU detail, very much · dark") {
        WindowPreviewFrame(scheme: .dark) { CPUDetailPreviewContent.state(.veryMuch) }
    }
#endif
