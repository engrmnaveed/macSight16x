// SPDX-License-Identifier: Apache-2.0

import SwiftUI

extension EnvironmentValues {
    /// The most height a tab's page takes. Infinity, as for an image, is all of its own, with nothing that scrolls.
    @Entry var settingsTabLimit: CGFloat = .infinity
}

public extension View {
    /// Has the tab of Settings in this view take no more than a height, and scroll past it.
    func settingsTab(atMost height: CGFloat) -> some View {
        environment(\.settingsTabLimit, height)
    }
}

/// A tab's page: its sections one under another, at the window's width and as high as they are (E1, E2: `.setbody`),
/// up to the limit that the window gives every tab. Past it the page scrolls, as a pane of System Settings does.
struct SettingsPage<Sections: View>: View {
    @Environment(\.settingsTabLimit) private var heightLimit
    @ViewBuilder let sections: Sections

    var body: some View {
        ScrollsPastLimit(limit: heightLimit.isFinite ? .points(heightLimit) : .whole) {
            VStack(alignment: .leading, spacing: SettingsLayout.sectionSpacing) { sections }
                .padding(SettingsLayout.contentInsets)
                .frame(width: SettingsLayout.width)
                .fixedSize(horizontal: false, vertical: true)
                .frameProbe("page")
                // A scroll bar that always shows takes its width from what scrolls. It stands in the page's margin, so
                // the page keeps its width and its lines break where they did.
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                .frameProbe("room")
        }
        // A page that goes on past the window's edge says so as it opens, where macOS hides scroll bars.
        .scrollIndicatorsFlash(onAppear: true)
        .frame(width: SettingsLayout.width)
        .background(SightColor.surface0)
        .frameProbe("window")
    }
}

/// A line of small words under a card of Settings, in from its edge as a section's title is (E2).
struct SettingsNote: View {
    let text: String
    /// What the frame checks call the line.
    let probe: String

    var body: some View {
        Text(verbatim: text)
            .sightType(.caption)
            .foregroundStyle(SightColor.ink2)
            .fixedSize(horizontal: false, vertical: true)
            .frameProbe(probe)
            .padding(.horizontal, SettingsLayout.titleInset)
    }
}

/// A titled card of rows in a tab of Settings (E1: `section`, `.lbl` and `.card`), with a line under it if it has one.
/// The title is a heading for VoiceOver.
struct SettingsSection<Rows: View>: View {
    let title: String
    var note: String?
    /// What the frame checks call the section.
    let probe: String
    @ViewBuilder let rows: Rows

    var body: some View {
        VStack(alignment: .leading, spacing: SettingsLayout.titleSpacing) {
            // `.lbl` in the frame is 11/14 semibold, which no type token is; `caption` is the nearest (as System's).
            Text(verbatim: title)
                .sightType(.caption)
                .foregroundStyle(SightColor.ink3)
                .accessibilityAddTraits(.isHeader)
                .frameProbe(probe + ".title")
                .padding(.horizontal, SettingsLayout.titleInset)
            VStack(spacing: 0) { rows }
                .systemCard()
                .frameProbe(probe + ".card")
            if let note {
                SettingsNote(text: note, probe: probe + ".note")
            }
        }
    }
}

/// One row of a card in Settings (E1: `.setrow`): a mark if it has one, its name, a line under it, and its controls
/// at the end.
///
/// The name and the line are read as one element, before the controls. A row with no line leaves its name to its
/// control, which carries it, so it is not read twice. What the row is for can have a second line under it, which says
/// how that stands now.
struct SettingsRow<Mark: View, Controls: View>: View {
    let title: String
    var caption: String?
    var status: String?
    /// What the frame checks call the row.
    let probe: String
    @ViewBuilder let mark: Mark
    @ViewBuilder let controls: Controls

    var body: some View {
        HStack(spacing: SettingsLayout.rowSpacing) {
            mark
            words
                .frame(maxWidth: .infinity, alignment: .leading)
            controls
        }
        .padding(SettingsLayout.rowInsets)
        .frame(minHeight: SettingsLayout.rowHeight)
        .frameProbe(probe)
    }

    @ViewBuilder private var words: some View {
        if let caption {
            VStack(alignment: .leading, spacing: 0) {
                name
                Text(verbatim: caption)
                    .sightType(.caption)
                    .foregroundStyle(SightColor.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                    .frameProbe(probe + ".caption")
                if let status {
                    Text(verbatim: status)
                        .sightType(.caption)
                        .foregroundStyle(SightColor.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .frameProbe(probe + ".status")
                        .padding(.top, SettingsLayout.titleSpacing)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isStaticText)
            .accessibilityLabel(title)
            .accessibilityValue([caption, status].compactMap(\.self).joined(separator: " "))
        } else {
            name.accessibilityHidden(true)
        }
    }

    private var name: some View {
        Text(verbatim: title)
            .sightType(.body)
            .foregroundStyle(SightColor.ink)
            .fixedSize(horizontal: false, vertical: true)
            .frameProbe(probe + ".name")
    }
}

extension SettingsRow where Mark == EmptyView {
    /// Makes a row with no mark.
    init(
        title: String,
        caption: String? = nil,
        status: String? = nil,
        probe: String,
        @ViewBuilder controls: () -> Controls
    ) {
        self.init(
            title: title, caption: caption, status: status, probe: probe, mark: { EmptyView() }, controls: controls
        )
    }
}
