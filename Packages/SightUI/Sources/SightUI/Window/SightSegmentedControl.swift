// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// The design system's segmented control (`.seg`; artboard 00): segments in a `surface-2` well with a `line-strong`
/// border, the selected one in `accent-soft` with an inset `accent` line, the others `surface-3` while hovered.
///
/// It is drawn from tokens so it looks the same in the toolbar, wherever the toolbar is hosted. Each segment is a
/// button, so Tab reaches it under full keyboard access and Space chooses it; VoiceOver reads a native segmented
/// picker in its place, with the control's name and each segment's (`accessibilityRepresentation`), laid out in the
/// drawn control's bounds. That picker keeps its label's width at the leading edge and gives its segments equal
/// widths, so a segment's accessibility frame is not yet its drawn frame (views.md 13.8). A segment's
/// help tag shows on hover. A segment can be disabled (`isEnabled`): it is drawn faded (`.seg>[disabled]`), cannot be
/// chosen, and VoiceOver reads it as dimmed, with its help tag saying why. Nothing animates.
struct SightSegmentedControl<Value: Hashable, Segment: View>: View {
    /// What VoiceOver calls the control.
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
        HStack(spacing: WindowLayout.segmentInset) {
            ForEach(Array(options.enumerated()), id: \.element) { index, value in
                let isSelected = value == selection
                Button {
                    selection = value
                } label: {
                    segment(value, isSelected)
                }
                .buttonStyle(SegmentButtonStyle(isSelected: isSelected))
                .disabled(!isEnabled(value))
                .opacity(isEnabled(value) ? 1 : WindowLayout.disabledSegmentOpacity)
                .helpTag(help(value))
                .frameProbe("\(probe).segment.\(index)")
            }
        }
        // The border is drawn inside the control's edge, so the segments sit a hairline and the inset in.
        .padding(HairlineDivider.width + WindowLayout.segmentInset)
        .frame(height: WindowLayout.segmentedHeight)
        .background(SightColor.surface2, in: well)
        .overlay(well.strokeBorder(SightColor.lineStrong, lineWidth: HairlineDivider.width))
        .fixedSize()
        .accessibilityHidden(true)
        // The picker VoiceOver reads is laid out in the size its view is offered, not the size drawn, so it stands on
        // an overlay, which is offered exactly the drawn control's size. Placed on the control itself, it took what
        // the control's container offered: in the content area, the whole width and part of the height.
        .overlay {
            Color.clear
                .accessibilityRepresentation { picker }
                .allowsHitTesting(false)
        }
        .frameProbe(probe)
    }

    /// The native segmented picker VoiceOver reads in the control's place.
    private var picker: some View {
        Picker(label, selection: $selection) {
            ForEach(options, id: \.self) { value in
                Text(verbatim: name(value))
                    .spoken(WindowSpoken.segment(name(value), help: help(value)))
                    .disabled(!isEnabled(value))
                    .tag(value)
            }
        }
        .pickerStyle(.segmented)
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
