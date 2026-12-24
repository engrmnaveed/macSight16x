// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// The meter's rows, from its top down, each with its switch (E2, "Meter rows"). Only the rows this build can light
/// are listed (`MeterArrangement.listed`).
///
/// A row goes to another place in four ways: dragged there; one place at a time with the arrow keys, while it has the
/// keyboard's focus; from its own menu; and by VoiceOver's actions. Nothing animates: the rows make room at once.
struct MeterRowsList: View {
    @Binding var arrangement: MeterArrangement

    /// The row being dragged. A drag that ends in any way, as when the window goes, puts every row back by itself.
    @GestureState private var drag: MeterRowDrag?

    /// How far the pointer goes before a press is a drag, so a click never moves a row.
    private static let dragStart: CGFloat = 3

    var body: some View {
        let rows = arrangement.listed
        VStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.element) { place, row in
                MeterRowLine(arrangement: $arrangement, row: row, place: place, count: rows.count)
                    .background { carried(place) }
                    .overlay(alignment: .top) {
                        if place > 0 {
                            HairlineDivider()
                        }
                    }
                    .frameProbe("row.\(row.rawValue)")
                    .offset(y: drag?.offset(at: place) ?? 0)
                    .zIndex(drag?.from == place ? 1 : 0)
                    .gesture(dragging(row, from: place, of: rows.count))
            }
        }
    }

    /// What covers the rows under the one that is dragged.
    @ViewBuilder private func carried(_ place: Int) -> some View {
        if drag?.from == place {
            RoundedRectangle(cornerRadius: SightRadius.radiusMd, style: .continuous)
                .fill(SightColor.surface3)
                .padding(SettingsLayout.meterRowEdge)
        }
    }

    /// The distance is counted in the window, since the row itself moves with the drag.
    private func dragging(_ row: MeterRow, from place: Int, of count: Int) -> some Gesture {
        DragGesture(minimumDistance: Self.dragStart, coordinateSpace: .global)
            .updating($drag) { value, drag, _ in
                drag = MeterRowDrag(from: place, count: count, distance: value.translation.height)
            }
            .onEnded { value in
                let drag = MeterRowDrag(from: place, count: count, distance: value.translation.height)
                arrangement.move(row, to: drag.place)
            }
    }
}

/// One row of the list (E2: `.setrow` with a `.grip`): its name with its place, which is what is moved, and its switch.
private struct MeterRowLine: View {
    @Binding var arrangement: MeterArrangement
    let row: MeterRow
    let place: Int
    let count: Int

    var body: some View {
        HStack(spacing: SettingsLayout.rowSpacing) {
            handle
            SettingsSwitch(label: SettingsText.showRow(row), isOn: arrangement.isShown(row)) {
                arrangement.setShown($0, for: row)
            }
            .disabled(!arrangement.canChange(row))
            .frameProbe("row.\(row.rawValue).switch")
        }
        .padding(SettingsLayout.meterRowInsets)
        .frame(height: SettingsLayout.meterRowHeight)
        .contentShape(Rectangle())
    }

    /// The grip and the name, as far as the switch. The place it says is the one in this list, with the rows that are
    /// off counted, so "Move up" always changes it.
    private var handle: some View {
        HStack(spacing: SettingsLayout.rowSpacing) {
            Grip().frameProbe("row.\(row.rawValue).grip")
            Text(verbatim: SettingsText.meterRow(row))
                .sightType(.body)
                .foregroundStyle(SightColor.ink)
                .frameProbe("row.\(row.rawValue).name")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .contentShape(.focusEffect, RoundedRectangle(cornerRadius: SightRadius.radiusSm, style: .continuous))
        .focusable(true, interactions: .activate)
        .onKeyPress(.upArrow) { move(.higher) }
        .onKeyPress(.downArrow) { move(.lower) }
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isStaticText)
        .accessibilityLabel(SettingsText.meterRow(row))
        .accessibilityValue(SettingsText.place(place + 1, of: count))
        .accessibilityActions {
            ForEach(MeterArrangement.Step.allCases.filter { arrangement.canMove(row, $0) }, id: \.self) { step in
                Button(SettingsText.move(step)) { move(step) }
            }
        }
        .contextMenu {
            ForEach(MeterArrangement.Step.allCases, id: \.self) { step in
                Button(SettingsText.move(step)) { move(step) }
                    .disabled(!arrangement.canMove(row, step))
            }
        }
    }

    /// Moves the row one place. A key at an end of the list is left to whoever else wants it.
    @discardableResult
    private func move(_ step: MeterArrangement.Step) -> KeyPress.Result {
        guard arrangement.canMove(row, step) else { return .ignored }
        arrangement.move(row, step)
        return .handled
    }
}

/// The two short lines that say a row can be dragged (E2: `.grip`).
private struct Grip: View {
    var body: some View {
        VStack(spacing: SettingsLayout.gripGap) {
            ForEach(0 ..< 2, id: \.self) { _ in
                Rectangle()
                    .fill(SightColor.ink3)
                    .frame(width: SettingsLayout.gripSize.width, height: SettingsLayout.gripSize.height)
            }
        }
    }
}
