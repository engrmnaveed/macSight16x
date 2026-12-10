// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// The main window's sidebar (screen-spec B; X2): a native list in the sidebar style, named "Sections", listing the
/// sections it is given in the frames' order.
///
/// The list is the system's, so VoiceOver reads a row with its selection ("System, selected") and the arrow keys move
/// between rows. Its glass is the system's sidebar material; with Increase Contrast or Reduce Transparency the list
/// is drawn on opaque `surface-0` (tokens.json, `increaseContrast.rules`). Each row is drawn from tokens
/// (`SidebarRow`). Whether the system's own selection highlight shows around a row's `accent-soft` is a **Verify**
/// item (views.md §7).
struct WindowSidebar: View {
    let sections: [MainSection]
    @Binding var selection: MainSection

    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.sightIncreasedContrast) private var contrastOverride
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.sightReducedTransparency) private var transparencyOverride

    var body: some View {
        List(selection: listSelection) {
            ForEach(sections) { section in
                SidebarRow(section: section, isSelected: section == selection)
                    .tag(section)
                    .listRowInsets(EdgeInsets())
            }
        }
        .listStyle(.sidebar)
        .scrollContentBackground(isOpaque ? .hidden : .automatic)
        .background {
            if isOpaque {
                SightColor.surface0
            }
        }
        .accessibilityLabel(WindowText.sections)
    }

    /// The list's selection: a section is always selected, so clearing it changes nothing.
    private var listSelection: Binding<MainSection?> {
        Binding {
            selection
        } set: { section in
            if let section {
                selection = section
            }
        }
    }

    /// Whether the sidebar is drawn opaque: Increase Contrast or Reduce Transparency is on.
    private var isOpaque: Bool {
        increasedContrast(contrastOverride, system: contrast) || (transparencyOverride ?? reduceTransparency)
    }
}
