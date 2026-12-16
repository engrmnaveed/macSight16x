// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// The design system's segmented control (`.seg`; artboard 00): segments in a `surface-2` well with a `line-strong`
/// border, the selected one in `accent-soft` with an inset `accent` line, the others `surface-3` while hovered.
///
/// It is drawn from tokens so it looks the same in the toolbar, wherever the toolbar is hosted. Each segment is a
/// button, so Tab reaches it under full keyboard access and Space chooses it. Each button is also the segment's
/// accessibility element, so its frame is the drawn segment's own; the buttons sit in one group that carries the
/// control's name (`accessibilityElement(children: .contain)`). What each segment says comes from `SegmentSpoken`:
/// VoiceOver should read the control's name as the group's, then for each segment its name ("Glance"), "button",
/// "selected" on the chosen one (the selected trait), "dimmed" on one that cannot be chosen, and its help tag as the
/// hint; pressing it chooses it. **Verify** by ear with VoiceOver (views.md §7.8): that the chosen segment is heard as
/// selected, and the group's name as the control's. A segment's help tag shows on hover. A segment can be disabled
/// (`isEnabled`): it is drawn faded (`.seg>[disabled]`) and cannot be chosen. Nothing animates.
struct SightSegmentedControl<Value: Hashable, Segment: View>: View {
    /// What VoiceOver calls the control: the group's name.
    let label: String
    /// The segments, in order.
    let options: [Value]
    @Binding var selection: Value
    /// What VoiceOver calls a segment.
    let name: (Value) -> String
    /// A segment's help tag, if it has one.
    var help: (Value) -> String? = { _ in nil }
    /// Whether a segment can be chosen.
    var isEnabled: (Value) -> Bool = { _ in true }
    /// The prefix of the parts' probe names, for the frame checks.
    let probe: String
    /// A segment's content, given whether it is selected.
    @ViewBuilder let segment: (Value, Bool) -> Segment

    var body: some View {
        let well = RoundedRectangle(cornerRadius: WindowLayout.segmentedRadius, style: .continuous)
        let spoken = SegmentSpoken.segments(
            options, selection: selection, name: name, help: help, isEnabled: isEnabled
        )
        HStack(spacing: WindowLayout.segmentInset) {
            ForEach(Array(zip(options, spoken).enumerated()), id: \.element.0) { index, pair in
                let (value, said) = pair
                Button {
                    selection = value
                } label: {
                    segment(value, said.isSelected)
                }
                .buttonStyle(SegmentButtonStyle(isSelected: said.isSelected))
                .disabled(!said.isEnabled)
                .opacity(said.isEnabled ? 1 : WindowLayout.disabledSegmentOpacity)
                .helpTag(help(value))
                .spoken(said.element)
                .accessibilityAddTraits(said.traits)
                .frameProbe("\(probe).segment.\(index)")
            }
        }
        // The border is drawn inside the control's edge, so the segments sit a hairline and the inset in.
        .padding(HairlineDivider.width + WindowLayout.segmentInset)
        .frame(height: WindowLayout.segmentedHeight)
        .background(SightColor.surface2, in: well)
        .overlay(well.strokeBorder(SightColor.lineStrong, lineWidth: HairlineDivider.width))
        .fixedSize()
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
        .frameProbe(probe)
    }
}

/// One segment: `size-hit` tall, padded across, with the concentric 6 pt corners.
private struct SegmentButtonStyle: ButtonStyle {
    let isSelected: Bool

    func makeBody(configuration: Configuration) -> some View {
        SegmentBody(isSelected: isSelected, configuration: configuration)
    }
}

private struct SegmentBody: View {
    let isSelected: Bool
    let configuration: ButtonStyleConfiguration

    @State private var isHovered = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: WindowLayout.segmentRadius, style: .continuous)
        configuration.label
            .lineLimit(1)
            .padding(.horizontal, WindowLayout.segmentPadding)
            .frame(height: WindowLayout.segmentHeight)
            .background(fill, in: shape)
            .overlay {
                if isSelected {
                    shape.strokeBorder(SightColor.accent, lineWidth: HairlineDivider.width)
                }
            }
            .contentShape(shape)
            .onHover { isHovered = $0 }
    }

    private var fill: Color {
        if isSelected {
            return SightColor.accentSoft
        }
        return isHovered || configuration.isPressed ? SightColor.surface3 : .clear
    }
}
