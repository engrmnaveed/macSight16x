// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// The list at the side of a window of Sight's: a native list in the sidebar style, with one of its items always
/// selected.
///
/// The list is the system's, so VoiceOver reads a row with its selection ("System, selected") and the arrow keys move
/// between rows. Its glass is the system's sidebar material; with Increase Contrast or Reduce Transparency the list
/// is drawn on opaque `surface-0` (tokens.json, `increaseContrast.rules`).
struct SidebarList<Item: Hashable, Rows: View>: View {
    /// What VoiceOver calls the list.
    let name: String
    @Binding var selection: Item
    /// The rows, each that can be selected with its item as its tag.
    @ViewBuilder let rows: Rows

    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.sightIncreasedContrast) private var contrastOverride
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.sightReducedTransparency) private var transparencyOverride

    var body: some View {
        List(selection: listSelection) { rows }
            .listStyle(.sidebar)
            .scrollContentBackground(isOpaque ? .hidden : .automatic)
            .background {
                if isOpaque {
                    SightColor.surface0
                }
            }
            .accessibilityLabel(name)
    }

    /// The list's selection: an item is always selected, so clearing it changes nothing.
    private var listSelection: Binding<Item?> {
        Binding {
            selection
        } set: { item in
            if let item {
                selection = item
            }
        }
    }

    /// Whether the sidebar is drawn opaque: Increase Contrast or Reduce Transparency is on.
    private var isOpaque: Bool {
        increasedContrast(contrastOverride, system: contrast) || (transparencyOverride ?? reduceTransparency)
    }
}
