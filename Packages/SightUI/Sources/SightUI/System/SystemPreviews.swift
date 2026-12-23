// SPDX-License-Identifier: Apache-2.0

import SightCore
import SwiftUI

// Previews are for debug builds: previews and tests. A release build has none.
#if DEBUG

    /// The System overview as the window gives it room, for previews and the frame checks: in the content area under
    /// the toolbar, at the depth asked, every setting a render reads fixed, and drawn whole because a scrolled region
    /// does not render into an image.
    @MainActor
    enum SystemPreviewContent {
        /// A size of the content area, as the frames give it: the first window's 972 × 708 (1180 × 760 less the
        /// sidebar and the toolbar), the smallest's 752 × 548, and F7's 620 × 400 crops.
        static let first = WindowLayout.detailSize(window: WindowLayout.firstSize)
        static let minimum = WindowLayout.detailSize(window: WindowLayout.minimumSize)
        static let crop = CGSize(width: 620, height: 400)

        /// An overview in the content area, the part the app passes to the window as a section's content.
        static func content(
            _ overview: SystemOverview,
            depth: Depth,
            size: CGSize = first,
            open: Set<ProcessList.RowID> = []
        ) -> some View {
            WindowContentArea {
                SystemOverviewView(overview, open: open, onOpenCPU: {}, onTurnOnProtection: {})
            }
            .environment(\.sightDepth, depth)
            .environment(\.systemOverviewScrolls, false)
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .clipped()
            .frameProbe("content")
        }

        /// The overview at its own height at a width, to see how tall it is where the window would scroll.
        static func whole(
            _ overview: SystemOverview,
            depth: Depth,
            width: CGFloat = first.width,
            open: Set<ProcessList.RowID> = []
        ) -> some View {
            SystemOverviewView(overview, open: open, onOpenCPU: {}, onTurnOnProtection: {})
                .environment(\.sightDepth, depth)
                .environment(\.systemOverviewScrolls, false)
                .frame(width: width, alignment: .topLeading)
                .frameProbe("content")
        }

        /// B16 over a range at a depth. At 1× and 4× it is the window's content area at a size, with the table's apps
        /// closed: two rows of panels and the table fit the first window. At 16× the first app is open, to show the
        /// pid on its process rows, and it is drawn as tall as it is, since the window would scroll.
        @ViewBuilder
        static func overview(_ range: ChartRange = .lastHour, depth: Depth, size: CGSize = first) -> some View {
            if depth == .inspect {
                whole(
                    SystemSamples.overview(range),
                    depth: depth,
                    width: size.width,
                    open: [SystemSamples.app("Claude Code")]
                )
            } else {
                content(SystemSamples.overview(range), depth: depth, size: size)
            }
        }

        /// F7's six states, as 4× shows them, in the crop's 620 width and as tall as they are: at two columns a 400
        /// high crop shows only the first row of panels, which would not show most of the states.
        static func state(_ state: State) -> some View {
            whole(
                state.overview,
                depth: .detail,
                width: crop.width,
                open: state == .veryMuch ? SystemSamples.tableOpen : []
            )
        }

        /// What the Sensors panel becomes when something in it cannot be read, as 4× shows it, each in a first window's
        /// column: fans that stand still, a Mac with no fans, fans that cannot be read (F7), one fan and one part
        /// missing, a silent sensor that takes the hottest with it, and the fans alone.
        static func sensorsStates() -> some View {
            HStack(alignment: .top, spacing: SystemLayout.gridGap) {
                ForEach(Array(SystemSamples.sensorsStates.enumerated()), id: \.offset) { _, panel in
                    let overview = SystemSamples.overview(sensors: panel)
                    if let model = SystemPanelModel.make(.sensors, in: overview, formatter: FixedRendering.formatter) {
                        SystemPanelView(
                            model: model, range: overview.range, window: overview.window, caption: nil, onOpen: nil
                        )
                        .frame(width: 300)
                        .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(WindowLayout.contentInsets)
            .environment(\.sightDepth, .detail)
        }

        /// F7's states.
        enum State: String, CaseIterable {
            case empty, loading, unavailable, offline
            case veryLittle = "very-little"
            case veryMuch = "very-much"

            @MainActor
            var overview: SystemOverview {
                switch self {
                case .empty: SystemSamples.collecting
                case .loading: SystemSamples.loading
                case .unavailable: SystemSamples.unavailable
                case .veryLittle: SystemSamples.veryLittle
                case .veryMuch: SystemSamples.overview()
                case .offline: SystemSamples.offline
                }
            }
        }
    }

    #Preview("B16 System, 1× · light") {
        WindowPreviewFrame(scheme: .light) { SystemPreviewContent.overview(depth: .glance) }
    }

    #Preview("B16 System, 1× · dark") {
        WindowPreviewFrame(scheme: .dark) { SystemPreviewContent.overview(depth: .glance) }
    }

    #Preview("B16 System, 4× · light") {
        WindowPreviewFrame(scheme: .light) { SystemPreviewContent.overview(depth: .detail) }
    }

    #Preview("B16 System, 4× · dark") {
        WindowPreviewFrame(scheme: .dark) { SystemPreviewContent.overview(depth: .detail) }
    }

    #Preview("B16 System, 16× · light") {
        WindowPreviewFrame(scheme: .light) { SystemPreviewContent.overview(depth: .inspect) }
    }

    #Preview("B16 System, 16× · dark") {
        WindowPreviewFrame(scheme: .dark) { SystemPreviewContent.overview(depth: .inspect) }
    }

    #Preview("B16 System, smallest window, two columns, 4× · light") {
        WindowPreviewFrame(scheme: .light) {
            SystemPreviewContent.overview(depth: .detail, size: SystemPreviewContent.minimum)
        }
    }

    #Preview("B16 System, 7 days with a break, 4× · dark") {
        WindowPreviewFrame(scheme: .dark) { SystemPreviewContent.overview(.last7Days, depth: .detail) }
    }

    #Preview("B16 System, 24 hours, 1× · light") {
        WindowPreviewFrame(scheme: .light) { SystemPreviewContent.overview(.last24Hours, depth: .glance) }
    }

    #Preview("B16 System, Increase Contrast, 4× · light") {
        WindowPreviewFrame(scheme: .light, increasedContrast: true) {
            SystemPreviewContent.overview(depth: .detail)
        }
    }

    #Preview("B16 System, Increase Contrast, 4× · dark") {
        WindowPreviewFrame(scheme: .dark, increasedContrast: true) {
            SystemPreviewContent.overview(depth: .detail)
        }
    }

    #Preview("B16 System, Reduce Transparency, 4× · dark") {
        // Nothing in System is glass, so Reduce Transparency changes nothing: it is here to show that.
        WindowPreviewFrame(scheme: .dark) {
            SystemPreviewContent.overview(depth: .detail).environment(\.sightReducedTransparency, true)
        }
    }

    #Preview("B16 System, the Sensors panel's states, 4× · light") {
        WindowPreviewFrame(scheme: .light) { SystemPreviewContent.sensorsStates() }
    }

    #Preview("B16 System, the Sensors panel's states, 4× · dark") {
        WindowPreviewFrame(scheme: .dark) { SystemPreviewContent.sensorsStates() }
    }

    #Preview("F7 System, empty · light") {
        WindowPreviewFrame(scheme: .light) { SystemPreviewContent.state(.empty) }
    }

    #Preview("F7 System, loading · light") {
        WindowPreviewFrame(scheme: .light) { SystemPreviewContent.state(.loading) }
    }

    #Preview("F7 System, unavailable · light") {
        WindowPreviewFrame(scheme: .light) { SystemPreviewContent.state(.unavailable) }
    }

    #Preview("F7 System, very little · light") {
        WindowPreviewFrame(scheme: .light) { SystemPreviewContent.state(.veryLittle) }
    }

    #Preview("F7 System, very much · light") {
        WindowPreviewFrame(scheme: .light) { SystemPreviewContent.state(.veryMuch) }
    }

    #Preview("F7 System, offline · light") {
        WindowPreviewFrame(scheme: .light) { SystemPreviewContent.state(.offline) }
    }

    #Preview("F7 System, empty · dark") {
        WindowPreviewFrame(scheme: .dark) { SystemPreviewContent.state(.empty) }
    }

    #Preview("F7 System, loading · dark") {
        WindowPreviewFrame(scheme: .dark) { SystemPreviewContent.state(.loading) }
    }

    #Preview("F7 System, unavailable · dark") {
        WindowPreviewFrame(scheme: .dark) { SystemPreviewContent.state(.unavailable) }
    }

    #Preview("F7 System, very little · dark") {
        WindowPreviewFrame(scheme: .dark) { SystemPreviewContent.state(.veryLittle) }
    }

    #Preview("F7 System, very much · dark") {
        WindowPreviewFrame(scheme: .dark) { SystemPreviewContent.state(.veryMuch) }
    }

    #Preview("F7 System, offline · dark") {
        WindowPreviewFrame(scheme: .dark) { SystemPreviewContent.state(.offline) }
    }
#endif
