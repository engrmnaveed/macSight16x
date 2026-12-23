// SPDX-License-Identifier: Apache-2.0

import SightCore
import SwiftUI

/// The Sensors panel's list (B16): a row for each figure that can be read, as tall as a row of the other panels, with
/// more of them from 4×; and under them what is said of the fans when their speed cannot be read (F7).
struct SystemReadingRows: View {
    let readings: SystemPanelModel.Readings
    let missingNote: String?
    let probe: String

    @Environment(\.sightDepth) private var depth

    var body: some View {
        switch readings {
        case let .rows(all):
            let rows = all.filter { depth >= $0.depth }
            if !rows.isEmpty {
                VStack(spacing: 0) {
                    ForEach(rows) { row in
                        SystemReadingRow(row: row, probe: "\(probe).reading.\(row.id)")
                    }
                }
                .frameProbe(probe + ".readings")
                .accessibilityElement(children: .contain)
                .accessibilityLabel(SystemText.sensorsList)
            }
            if let missingNote {
                // Its own height: it stands under the rows, not in a chart's place.
                SystemUnavailableNote(text: missingNote, height: 0)
                    .frameProbe(probe + ".missing")
            }
        case .notRead:
            SystemSkeletonRows(label: SystemText.sensorsList)
                .frameProbe(probe + ".readings")
        }
    }
}

/// One figure of the Sensors panel (B16: `.tu`): its name and its value, with what the value is between them where the
/// row says so. No glyph: a sensor is not an app.
private struct SystemReadingRow: View {
    let row: SystemPanelModel.Reading
    let probe: String

    var body: some View {
        HStack(spacing: SightSpacing.space2) {
            Text(verbatim: row.name)
                .sightType(.body)
                .foregroundStyle(SightColor.ink)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frameProbe(probe + ".name")
            if let room = row.captionRoom ?? row.caption {
                // The words end where the figure begins, in the room the longest of them takes.
                Text(verbatim: room)
                    .hidden()
                    .overlay(alignment: .trailing) { Text(verbatim: row.caption ?? "").fixedSize() }
                    .sightType(.caption)
                    .foregroundStyle(SightColor.ink3)
                    .lineLimit(1)
                    .fixedSize()
                    .frameProbe(probe + ".caption")
            }
            ReadoutText(readout: row.figure, style: .data)
                .frameProbe(probe + ".figure")
        }
        .frame(minHeight: SystemLayout.rowHeight)
        .topHairline()
        .frameProbe(probe)
        .accessibilityElement(children: .ignore)
        .spoken(row.spoken)
    }
}

/// Three skeleton rows where a panel's list will be (F7, loading). VoiceOver reads the list's name and "not read yet".
struct SystemSkeletonRows: View {
    let label: String

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array([0.8, 0.6, 0.7].enumerated()), id: \.offset) { _, share in
                SystemSkeletonShare(share: share)
                    .frame(minHeight: SystemLayout.rowHeight)
                    .topHairline()
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(VitalsText.notReadYetSpoken)
    }
}
