// SPDX-License-Identifier: Apache-2.0

import SightCore
import SwiftUI

// Previews are for debug builds: previews and tests. A release build has none.
#if DEBUG

    /// A part of the main window at its own size, or a size given, for previews and the frame checks: every setting a
    /// render reads fixed, and Sight's Increase Contrast switch as asked.
    struct WindowPreviewFrame<Content: View>: View {
        let scheme: ColorScheme
        var increasedContrast = false
        @ViewBuilder let content: Content

        var body: some View {
            content
                .environment(\.sightIncreasedContrast, increasedContrast)
                .fixedSize()
                .coordinateSpace(.named(FrameProbe.space))
                .modifier(FixedRendering(scheme: scheme))
        }
    }

    /// The window's parts as the frames draw them, for previews, the frame checks and the reference images.
    @MainActor
    enum WindowPreviewContent {
        /// The depth dial at a depth.
        static func dial(_ depth: Depth) -> some View {
            DepthDial(depth: .constant(depth))
        }

        /// The dial at each depth, one under another (artboard 00).
        static func dials() -> some View {
            VStack(alignment: .leading, spacing: SightSpacing.space2) {
                ForEach(Depth.allCases, id: \.self) { dial($0) }
            }
            .padding(SightSpacing.space2)
            .background(SightColor.surface0)
        }

        /// System's range control on a range.
        static func range(_ range: SystemRange) -> some View {
            SystemRangeControl(range: .constant(range))
        }

        /// The range control on an hour and on 30 days.
        static func ranges() -> some View {
            VStack(alignment: .leading, spacing: SightSpacing.space2) {
                range(.hour)
                range(.month)
            }
            .padding(SightSpacing.space2)
            .background(SightColor.surface0)
        }

        /// A sidebar row, selected or not, as wide as the sidebar inside its padding.
        static func sidebarRow(_ section: MainSection = .system, selected: Bool) -> some View {
            SidebarRow(title: section.title, symbol: section.symbol, isSelected: selected)
                .frame(width: sidebarRowWidth)
        }

        /// A row's width in the previews: the sidebar less its padding on each side (`.side`: 10 px, off the scale:
        /// `space-2`). In the app the native list decides.
        static let sidebarRowWidth = WindowLayout.sidebarWidth - 2 * SightSpacing.space2

        /// A selected and an unselected row, on `surface-0` in place of the sidebar's glass, which a render does not
        /// draw.
        static func sidebarRows() -> some View {
            VStack(spacing: SightSpacing.space0_5) {
                sidebarRow(selected: true)
                sidebarRow(.agents, selected: false)
            }
            .padding(SightSpacing.space2)
            .background(SightColor.surface0)
        }

        /// The content area with System's placeholder, for a window of a size: 972 × 708 at the first size, 752 × 548
        /// at the minimum.
        static func contentArea(window: CGSize = WindowLayout.firstSize) -> some View {
            let size = WindowLayout.detailSize(window: window)
            return WindowContentArea { SectionPlaceholder() }
                .frame(width: size.width, height: size.height)
        }

        /// The toolbar's items laid out in the frames' order on a strip as wide as the detail area, for comparing with
        /// B16's and B17's `.tbar`. In the app the system lays out the toolbar (views.md §7); this is a picture of its
        /// items, not the toolbar.
        static func toolbar(route: SystemRoute, depth: Depth, subtitle: String?) -> some View {
            HStack(spacing: WindowLayout.toolbarSpacing) {
                if route == .cpu {
                    WindowBackButton(to: MainSection.system.title) {}
                        // The frame pulls the quiet back button 8 pt into the toolbar's padding (`margin-left: -8px`).
                        .padding(.leading, -SightSpacing.space2)
                }
                WindowTitle(route == .cpu ? WindowText.cpuTitle : MainSection.system.title, subtitle: subtitle)
                Spacer(minLength: 0)
                range(.hour)
                dial(depth)
            }
            .padding(.leading, WindowLayout.toolbarLeading)
            .padding(.trailing, WindowLayout.toolbarTrailing)
            .frame(width: WindowLayout.detailSize(window: WindowLayout.firstSize).width)
            .frame(height: WindowLayout.toolbarHeight)
            .background(SightColor.surface0)
            .overlay(alignment: .bottom) { HairlineDivider() }
            .frameProbe("toolbar")
        }

        /// The copy guide's demo mode notice, as the app passes it under the title in demo mode.
        static let demoSubtitle = "Demo mode: sample data and planned features"

        /// The window's whole content, for Xcode's canvas only: a render cannot draw the split view or the toolbar.
        static func window() -> some View {
            let state = MainWindowState(day: .seenInFull)
            return MainWindowView(state: state, subtitle: demoSubtitle) { _ in SectionPlaceholder() }
                .frame(width: WindowLayout.firstSize.width, height: WindowLayout.firstSize.height)
        }
    }

    #Preview("Main window, System placeholder, demo mode") {
        WindowPreviewContent.window()
    }

    #Preview("Toolbar items, B16 · light") {
        WindowPreviewFrame(scheme: .light) {
            WindowPreviewContent.toolbar(route: .overview, depth: .detail, subtitle: nil)
        }
    }

    #Preview("Toolbar items, B17, demo mode · dark") {
        WindowPreviewFrame(scheme: .dark) {
            WindowPreviewContent.toolbar(
                route: .cpu,
                depth: .inspect,
                subtitle: WindowPreviewContent.demoSubtitle
            )
        }
    }

    #Preview("Depth dial · light") {
        WindowPreviewFrame(scheme: .light) { WindowPreviewContent.dials() }
    }

    #Preview("Depth dial · dark") {
        WindowPreviewFrame(scheme: .dark) { WindowPreviewContent.dials() }
    }

    #Preview("Sidebar rows · light") {
        WindowPreviewFrame(scheme: .light) { WindowPreviewContent.sidebarRows() }
    }

    #Preview("Sidebar rows, Increase Contrast · dark") {
        WindowPreviewFrame(scheme: .dark, increasedContrast: true) { WindowPreviewContent.sidebarRows() }
    }
#endif
