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

/// The two rates a network header shows: data received and data sent, each as a readout of its own.
struct DropdownRates: Hashable {
    let received: VitalReadout
    let sent: VitalReadout
}

/// What stands at the right of a header: one value in `stat`, or, for the network (A7c), two rates.
enum DropdownHeaderValue: Hashable {
    /// One value in `stat`: CPU and memory (A7a, A7b).
    case stat(VitalReadout)
    /// ↓ received over ↑ sent, each in `body-strong` with its unit in `micro` (A7c: `.t-strong`), right-aligned.
    case rates(DropdownRates)
}

/// What every metric dropdown shares (A7): a header with the metric's name, a second line and the value now; the
/// middle; and a footer when there is somewhere to go. Past the height limit the middle scrolls between the header
/// and the footer, as Glance's does at its limit (A4).
///
/// In Glance the caller swaps the popover's content for the dropdown and passes `onBack`: a back button then leads
/// the header, with Command-[ as its key. As the dropdown opens there, the back button takes the keyboard's focus,
/// where the system lets a button have it (full keyboard access), and VoiceOver moves to the header, which says what
/// opened. What Escape does belongs to the popover's window (`GlanceToggle`, docs/engineering/views.md §6.11).
struct DropdownScaffold<Middle: View>: View {
    let title: String
    let detail: DropdownDetail?
    let value: DropdownHeaderValue
    let onBack: (@MainActor () -> Void)?
    let onOpenSystem: (@MainActor () -> Void)?
    @ViewBuilder let middle: Middle

    @Environment(\.dropdownHeightLimit) private var heightLimit
    @FocusState private var backIsFocused: Bool
    @AccessibilityFocusState private var headerIsRead: Bool

    /// A header with one value in `stat`.
    init(
        title: String,
        detail: DropdownDetail?,
        readout: VitalReadout,
        onBack: (@MainActor () -> Void)?,
        onOpenSystem: (@MainActor () -> Void)?,
        @ViewBuilder middle: () -> Middle
    ) {
        self.init(
            title: title,
            detail: detail,
            value: .stat(readout),
            onBack: onBack,
            onOpenSystem: onOpenSystem,
            middle: middle
        )
    }

    /// A header with the pair of rates, received over sent.
    init(
        title: String,
        detail: DropdownDetail?,
        rates: DropdownRates,
        onBack: (@MainActor () -> Void)?,
        onOpenSystem: (@MainActor () -> Void)?,
        @ViewBuilder middle: () -> Middle
    ) {
        self.init(
            title: title,
            detail: detail,
            value: .rates(rates),
            onBack: onBack,
            onOpenSystem: onOpenSystem,
            middle: middle
        )
    }

    private init(
        title: String,
        detail: DropdownDetail?,
        value: DropdownHeaderValue,
        onBack: (@MainActor () -> Void)?,
        onOpenSystem: (@MainActor () -> Void)?,
        @ViewBuilder middle: () -> Middle
    ) {
        self.title = title
        self.detail = detail
        self.value = value
        self.onBack = onBack
        self.onOpenSystem = onOpenSystem
        self.middle = middle()
    }

    var body: some View {
        VStack(spacing: 0) {
            header
                .frameProbe("header")
            HairlineDivider()
            if let middleLimit {
                // One copy of the middle, always in the scroll view, which is as tall as the middle until the limit.
                // While the middle fits, nothing scrolls and nothing bounces.
                ContentHeightLimit(limit: middleLimit) {
                    ScrollView { middle }
                        .scrollBounceBehavior(.basedOnSize)
                }
                .frameProbe("middle")
            } else {
                // With no limit there is nothing to scroll: the middle is drawn as it is, for images, which draw
                // nothing of a scroll view's content.
                middle
                    .frameProbe("middle")
            }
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
        .onAppear {
            guard onBack != nil else { return }
            backIsFocused = true
            headerIsRead = true
        }
    }

    /// The most the middle may take: the limit less the header, the footer and the lines between them.
    private var middleLimit: CGFloat? {
        guard heightLimit.isFinite else { return nil }
        let footer = onOpenSystem == nil ? 0 : GlanceLayout.footerHeight + HairlineDivider.width
        return max(heightLimit - GlanceLayout.headerHeight - HairlineDivider.width - footer, 0)
    }

    /// The back button when there is one; the name in `heading` over the second line in `caption`, `ink-2`; the
    /// value in `stat` on the right (A7: `header`). The name, the second line and the value are built again only when
    /// what they show or read changes (`DropdownHeaderContent`); a value's trend, which no dropdown shows, is not part
    /// of that.
    private var header: some View {
        HStack(spacing: SightSpacing.space3) {
            if let onBack {
                Button(action: onBack) {
                    Image(systemName: "chevron.left")
                        .font(TypeStyle.control.font)
                }
                .buttonStyle(.sightQuietGlyph)
                .keyboardShortcut(DropdownKeys.back)
                .focused($backIsFocused)
                .spoken(DropdownSpoken.back)
                .frameProbe("header.back")
            }
            DropdownHeaderContent(title: title, detail: detail, value: value.withoutTrend)
                .equatable()
                .accessibilityFocused($headerIsRead)
        }
        .padding(.leading, onBack == nil ? SightSpacing.space3 : SightSpacing.space2)
        .padding(.trailing, SightSpacing.space3)
        .frame(height: GlanceLayout.headerHeight)
    }

    /// The header as one heading: its name, then its value and second line.
    var headerSpoken: SpokenElement {
        DropdownHeaderContent(title: title, detail: detail, value: value).spoken
    }

    /// The header's help tag: why its value has none, when a source gave a cause.
    var headerHelp: String? {
        DropdownHeaderContent(title: title, detail: detail, value: value).help
    }
}

/// A dropdown's header but its back button: the name in `heading` over the second line in `caption`, `ink-2`, and the
/// value on the right, one heading for VoiceOver. Built again only when one of them changes (`View.equatable()`).
struct DropdownHeaderContent: View, Equatable {
    let title: String
    let detail: DropdownDetail?
    let value: DropdownHeaderValue

    @Environment(\.dropdownBuilds) private var builds

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.title == rhs.title && lhs.detail == rhs.detail && lhs.value == rhs.value
    }

    var body: some View {
        builds?.count(.header)
        return HStack(spacing: SightSpacing.space3) {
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
            headerValue
                .fixedSize()
                .frameProbe("header.value")
        }
        .accessibilityElement(children: .ignore)
        .spoken(spoken)
        .accessibilityAddTraits(.isHeader)
        .helpTag(help)
    }

    /// The value at the header's right: one in `stat`, or the pair of rates one over the other, each as wide as it is.
    @ViewBuilder
    private var headerValue: some View {
        switch value {
        case let .stat(readout):
            VitalStatValue(readout: readout)
        case let .rates(rates):
            VStack(alignment: .trailing, spacing: 0) {
                DropdownRateLine(direction: .received, readout: rates.received)
                    .frameProbe("header.received")
                DropdownRateLine(direction: .sent, readout: rates.sent)
                    .frameProbe("header.sent")
            }
        }
    }

    /// The header as one heading: its name, then its value and second line.
    var spoken: SpokenElement {
        switch value {
        case let .stat(readout): DropdownSpoken.header(title, readout: readout, detail: detail)
        case let .rates(rates): NetworkDropdownSpoken.header(title, rates: rates, detail: detail)
        }
    }

    /// The header's help tag: why its value has none, when a source gave a cause.
    var help: String? {
        switch value {
        case let .stat(readout): readout.help
        case let .rates(rates): NetworkDropdownSpoken.help(rates)
        }
    }
}

extension DropdownHeaderValue {
    /// The value without the trends of its readouts, which a header neither draws nor reads.
    var withoutTrend: DropdownHeaderValue {
        switch self {
        case let .stat(readout): .stat(readout.withoutTrend)
        case let .rates(rates):
            .rates(DropdownRates(received: rates.received.withoutTrend, sent: rates.sent.withoutTrend))
        }
    }
}

/// One rate of a dropdown's header: an arrow, the number in `body-strong` and the unit in `micro` (A7c: `.t-strong`
/// with a `.t-micro` unit), in the 18 pt line of `body-strong`. States without a value keep the arrow and put their
/// word, in `micro`, or a block after it, as the network tile's rates do (`VitalRateLine`, whose line is 16 pt to fit
/// the strip). The arrow is drawn, never read.
struct DropdownRateLine: View {
    let direction: VitalRateLine.Direction
    let readout: VitalReadout

    var body: some View {
        HStack(spacing: 0) {
            switch readout.shown {
            case let .quantity(quantity):
                Text(VitalValueText.quantity(quantity, number: .bodyStrong, unit: .micro, prefix: arrowPrefix))
            case let .text(text):
                Text(VitalValueText.run(arrowPrefix + text, .bodyStrong, SightColor.ink))
            case .invalid:
                Text(VitalValueText.run(arrowPrefix + SightFormatter.placeholder, .bodyStrong, SightColor.ink))
            case let .word(word):
                Text(
                    VitalValueText.run(arrowPrefix, .bodyStrong, SightColor.ink)
                        + VitalValueText.run(word, .micro, SightColor.ink3)
                )
            case .placeholderBlock:
                Text(VitalValueText.run(arrowPrefix, .bodyStrong, SightColor.ink))
                PlaceholderBlock()
            }
        }
        .lineHeight(.exact(points: TypeStyle.bodyStrong.lineHeight))
        .lineLimit(1)
        .frame(height: TypeStyle.bodyStrong.lineHeight, alignment: .trailing)
    }

    private var arrowPrefix: String {
        direction.arrow + " "
    }
}
