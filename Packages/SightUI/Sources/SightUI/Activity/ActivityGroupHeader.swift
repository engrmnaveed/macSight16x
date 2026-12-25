// SPDX-License-Identifier: Apache-2.0

import SightCore
import SwiftUI

/// A group's header (B3: `.grp`): `ActivityLayout.groupHeader` high, `space-4` before and after, on `surface-2`, its
/// words in `caption` and `ink-3`, and a hairline above it but for the first. An hour's header also shows its count,
/// in `micro` and `ink-3`, at the trailing edge (F2, Very much). It is opaque, so rows scroll under it where it sticks.
/// A heading for VoiceOver that reads its count.
///
/// The header of an hour that folds is a button too (views.md §13.8; no frame draws it): `size-row-compact` high with
/// a chevron, `surface-3` under the pointer, and while the hour is closed the programs of its lines in `caption` and
/// `ink`, on one line that is cut at its end, whole in a help tag.
struct ActivityGroupHeader: View {
    let group: ActivityGroup
    let now: Date
    let place: Int
    /// Whether any hour of the timeline folds, so that the header of one that does not keeps a chevron's space.
    var hasChevrons = false
    var isOpen = true
    var toggle: () -> Void = {}

    @Environment(\.sightFormatter) private var formatter
    @State private var isHovered = false

    var body: some View {
        let spoken = ActivitySpoken.header(group, now: now, formatter: formatter, isOpen: isOpen)
        VStack(spacing: 0) {
            if place > 0 {
                HairlineDivider()
            }
            if group.folds {
                // The button is the element: one put in its place would be read and could not be pressed.
                Button(action: toggle) {
                    row(height: SightSize.sizeRowCompact, chevron: isOpen ? .open : .closed)
                        .background(isHovered ? SightColor.surface3 : SightColor.surface2)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { isHovered = $0 }
                .spoken(spoken)
                .accessibilityAddTraits(.isHeader)
                .frameProbe("group.\(place)")
            } else {
                row(height: ActivityLayout.groupHeader, chevron: hasChevrons ? .space : .none)
                    .background(SightColor.surface2)
                    .frameProbe("group.\(place)")
                    .accessibilityElement(children: .ignore)
                    .spoken(spoken)
                    .accessibilityAddTraits(.isHeader)
            }
        }
    }

    private func row(height: CGFloat, chevron: ActivityChevron) -> some View {
        HStack(spacing: SightSpacing.space3) {
            ActivityChevronSpace(chevron: chevron, probe: "group.\(place)")
            Text(verbatim: group.heading(now: now, formatter: formatter))
                .sightType(.caption)
                .foregroundStyle(SightColor.ink3)
                .lineLimit(1)
                .fixedSize()
                .frameProbe("group.\(place).heading")
                .frame(minWidth: group.folds ? ActivityLayout.hourHeading : nil, alignment: .leading)
            if group.folds, !isOpen, let programs = group.programs {
                Text(programs.text)
                    .sightType(.caption)
                    .foregroundStyle(SightColor.ink)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .helpTag(programs.spoken)
                    .frameProbe("group.\(place).programs")
            }
            Spacer(minLength: 0)
            if group.showsCount {
                Text(verbatim: group.count(formatter: formatter))
                    .sightType(.micro)
                    .foregroundStyle(SightColor.ink3)
                    .lineLimit(1)
                    .fixedSize()
                    .frameProbe("group.\(place).count")
            }
        }
        .padding(.horizontal, SightSpacing.space4)
        .frame(maxWidth: .infinity, minHeight: height, maxHeight: height)
    }
}
