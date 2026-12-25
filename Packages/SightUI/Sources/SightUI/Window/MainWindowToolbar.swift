// SPDX-License-Identifier: Apache-2.0

import SightCore
import SwiftUI

/// The main window's toolbar items in the frames' order (B16, B17): the back button on a detail page and the title at
/// the leading edge; the section's range control and the depth dial at the trailing edge, the dial only where the
/// section offers more than one depth on the day the window shows (`MainWindowState.showsDepthDial`). Search and Pause
/// are left out until there is something to search (M2) and something to pause (M3): nothing that does nothing is shown
/// (decision 43 e).
///
/// Each item is a SwiftUI view that depends on nothing about where it is hosted (`WindowBackButton`, `WindowTitle`,
/// `SystemRangeControl`, `DepthDial`). Here they are SwiftUI toolbar items, which the window's hosting controller
/// bridges into the window's toolbar; if that bridging fails its **Verify**, an `NSToolbar` whose items hold the same
/// views in hosting views takes this type's place and nothing in the views changes (views.md §7). The system's glass
/// behind each item is turned off: the frames draw the toolbar solid on `surface-0` (X2).
struct MainWindowToolbar: ToolbarContent {
    @Bindable var state: MainWindowState
    let subtitle: String?

    var body: some ToolbarContent {
        ToolbarItemGroup(placement: .navigation) {
            if let page = state.backPage {
                WindowBackButton(to: page) { state.goBack() }
            }
            WindowTitle(state.title, subtitle: subtitle)
        }
        .sharedBackgroundVisibility(.hidden)
        // On macOS a primary action sits at the toolbar's leading edge, against the title. The frames put the
        // controls at the trailing edge, apart from each other: a flexible spacer takes them there, and a fixed
        // one keeps the range control and the dial apart.
        ToolbarSpacer(.flexible)
        if state.section.hasSystemRange {
            ToolbarItem(placement: .automatic) {
                SystemRangeControl(range: $state.systemRange)
            }
            .sharedBackgroundVisibility(.hidden)
            ToolbarSpacer(.fixed)
        }
        if state.showsDepthDial {
            ToolbarItem(placement: .automatic) {
                DepthDial(depth: depth, offered: state.offeredDepths, notOffered: state.depthNotOffered)
            }
            .sharedBackgroundVisibility(.hidden)
        }
    }

    /// The current section's depth, set through the state so it stays within the depths the section offers.
    private var depth: Binding<Depth> {
        Binding {
            state.depth
        } set: { depth in
            state.setDepth(depth)
        }
    }
}
