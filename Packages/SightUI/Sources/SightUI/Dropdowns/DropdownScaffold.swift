// SPDX-License-Identifier: Apache-2.0

import SightCore
import SwiftUI

extension EnvironmentValues {
    /// The tallest a dropdown is drawn before its middle scrolls. Previews and frame checks set `.infinity` to draw
    /// every part at once, since a scrolled region does not render into an image.
    @Entry var dropdownHeightLimit: CGFloat = DropdownLayout.maximumHeight
}

/// A dropdown's second line under its name, as drawn and as VoiceOver reads it: "12 cores"; "15 GB used of 24 GB",
/// read "15 gigabytes used of 24 gigabytes".
struct DropdownDetail: Hashable {
    let shown: String
    let spoken: String

    /// A second line read as it is drawn.
    init(_ text: String) {
        self.init(shown: text, spoken: text)
    }

    init(shown: String, spoken: String) {
        self.shown = shown
        self.spoken = spoken
    }
}

/// The key that returns from a dropdown to Glance: Command-[, as Back does across macOS.
@MainActor
enum DropdownKeys {
    static let back = KeyboardShortcut("[", modifiers: .command)
}

/// What every metric dropdown shares (A7): a header with the metric's name, a second line and the value now; the
/// middle; and a footer when there is somewhere to go. Past the height limit the middle scrolls between the header
/// and the footer, as Glance's does at its limit (A4).
///
/// In Glance the caller swaps the popover's content for the dropdown and passes `onBack`: a back button then leads
/// the header, with Command-[ as its key. What Escape does belongs to the popover's window (M1-10).
struct DropdownScaffold<Middle: View>: View {
    let title: String
    let detail: DropdownDetail?
    let readout: VitalReadout
    let onBack: (@MainActor () -> Void)?
    let onOpenSystem: (@MainActor () -> Void)?
    @ViewBuilder let middle: Middle

    @Environment(\.dropdownHeightLimit) private var heightLimit

    var body: some View {
        VStack(spacing: 0) {
            header
                .frameProbe("header")
            HairlineDivider()
            ViewThatFits(in: .vertical) {
                middle
                ScrollView { middle }
            }
            .frame(maxHeight: middleLimit)
            .frameProbe("middle")
            if let onOpenSystem {
                HairlineDivider()
                HStack(spacing: 0) {
                    Spacer(minLength: 0)
                    Button(DropdownText.openSystem, action: onOpenSystem)
                        .buttonStyle(.sightQuiet)
                        .frameProbe("footer.openSystem")
                }
                .padding(.horizontal, SightSpacing.space2)
                .frame(height: GlanceLayout.footerHeight)
                .frameProbe("footer")
            }
        }
        .frame(maxWidth: .infinity)
        .background(SightColor.surface0)
    }

    /// The most the middle may take: the limit less the header, the footer and the lines between them.
    private var middleLimit: CGFloat? {
        guard heightLimit.isFinite else { return nil }
        let footer = onOpenSystem == nil ? 0 : GlanceLayout.footerHeight + HairlineDivider.width
        return max(heightLimit - GlanceLayout.headerHeight - HairlineDivider.width - footer, 0)
    }

    /// The back button when there is one; the name in `heading` over the second line in `caption`, `ink-2`; the
    /// value in `stat` on the right (A7: `header`).
    private var header: some View {
        HStack(spacing: SightSpacing.space3) {
            if let onBack {
                Button(action: onBack) {
                    Image(systemName: "chevron.left")
                        .font(TypeStyle.control.font)
                }
                .buttonStyle(.sightQuietGlyph)
                .keyboardShortcut(DropdownKeys.back)
                .spoken(DropdownSpoken.back)
                .frameProbe("header.back")
            }
            HStack(spacing: SightSpacing.space3) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: title)
                        .sightType(.heading)
                        .foregroundStyle(SightColor.ink)
                        .frameProbe("header.title")
                    if let detail {
                        Text(verbatim: detail.shown)
                            .sightType(.caption)
                            .foregroundStyle(SightColor.ink2)
                            .frameProbe("header.detail")
                    }
                }
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                VitalStatValue(readout: readout)
                    .fixedSize()
                    .frameProbe("header.value")
            }
            .accessibilityElement(children: .ignore)
            .spoken(DropdownSpoken.header(title, readout: readout, detail: detail))
            .accessibilityAddTraits(.isHeader)
            .helpTag(readout.help)
        }
        .padding(.leading, onBack == nil ? SightSpacing.space3 : SightSpacing.space2)
        .padding(.trailing, SightSpacing.space3)
        .frame(height: GlanceLayout.headerHeight)
    }
}
