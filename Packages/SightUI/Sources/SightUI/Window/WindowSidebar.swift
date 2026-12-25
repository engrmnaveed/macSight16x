// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// The main window's sidebar (screen-spec B; X2): a native list (`SidebarList`), named "Sections", listing the sections
/// it is given in the frames' order.
///
/// Each row is drawn from tokens (`SidebarRow`). Whether the system's own selection highlight shows around a row's
/// `accent-soft` is a **Verify** item (views.md §7).
struct WindowSidebar: View {
    let sections: [MainSection]
    @Binding var selection: MainSection

    var body: some View {
        SidebarList(name: WindowText.sections, selection: $selection) {
            ForEach(sections) { section in
                SidebarRow(title: section.title, symbol: section.symbol, isSelected: section == selection)
                    .tag(section)
                    .listRowInsets(EdgeInsets())
            }
        }
    }
}
