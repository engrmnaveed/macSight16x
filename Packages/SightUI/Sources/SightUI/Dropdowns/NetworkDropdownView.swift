// SPDX-License-Identifier: Apache-2.0

import SightCore
import SwiftUI

/// The network dropdown (A7c): the rates received and sent now, a chart of the last hour with the sent line dashed,
/// the Mac's own address on its network ports, and the one sentence that says what Sight cannot see yet.
///
/// The header's second line reads "Offline" while the Mac is not connected and is otherwise absent. The frame also
/// draws today's totals, the network's name, how the Mac is connected, the public address and the top users by data;
/// each needs a source no documented interface gives yet, so each is left out, with no placeholder and no empty row
/// (`docs/engineering/views.md` §6.5).
public struct NetworkDropdownView: View {
    private let model: NetworkDropdown
    private let onBack: (@MainActor () -> Void)?
    private let onOpenSystem: (@MainActor () -> Void)?

    @Environment(\.sightFormatter) private var formatter

    /// Makes the dropdown.
    ///
    /// - Parameters:
    ///   - model: What it shows.
    ///   - onBack: Returns to Glance, when the dropdown took Glance's place. Without it there is no back button.
    ///   - onOpenSystem: Opens the System section (M1-13). Without it there is no footer.
    public init(
        _ model: NetworkDropdown,
        onBack: (@MainActor () -> Void)? = nil,
        onOpenSystem: (@MainActor () -> Void)? = nil
    ) {
        self.model = model
        self.onBack = onBack
        self.onOpenSystem = onOpenSystem
    }

    public var body: some View {
        DropdownScaffold(
            title: VitalsText.network,
            detail: model.detail(),
            rates: model.rates(formatter),
            onBack: onBack,
            onOpenSystem: onOpenSystem
        ) {
            VStack(spacing: 0) {
                VitalChart(
                    name: VitalsText.network,
                    series: [
                        ChartSeries(label: NetworkDropdownText.received, metric: model.received, line: .solid),
                        ChartSeries(label: NetworkDropdownText.sent, metric: model.sent, line: .dashed),
                    ],
                    window: model.window,
                    span: model.span
                )
                .frameProbe("chart")
                HairlineDivider()
                PrivateAddressRow(state: model.privateAddress)
                    .frameProbe("privateAddress")
                HairlineDivider()
                Text(verbatim: NetworkDropdownText.noUsers)
                    .sightType(.caption)
                    .foregroundStyle(SightColor.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, SightSpacing.space3)
                    .padding(.vertical, SightSpacing.space2)
                    .background(SightColor.surface1)
                    .frameProbe("note")
            }
        }
    }
}

/// The Mac's own address on its network ports (A7c: a `.tr` with the label and `.t-data-s`): the label in `caption`,
/// `ink-2`, and each address in `data-small`, `ink`, right-aligned, one over the next. Before the facts are read it has
/// a block in the address's place, where they cannot be read "Unavailable", and where they were read and hold none
/// "None": unknown is never "None". An address too long to sit beside its label goes under it.
private struct PrivateAddressRow: View {
    let state: NetworkDropdown.PrivateAddress

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: SightSpacing.space3) {
                label
                Spacer(minLength: 0)
                value(alignment: .trailing)
            }
            VStack(alignment: .leading, spacing: 0) {
                label
                value(alignment: .leading)
            }
        }
        .padding(.horizontal, SightSpacing.space3)
        .padding(.vertical, SightSpacing.space1)
        .frame(maxWidth: .infinity, minHeight: SightSize.sizeRowCompact, alignment: .leading)
        .background(SightColor.surface1)
        .accessibilityElement(children: .ignore)
        .spoken(NetworkDropdownSpoken.privateAddress(state))
    }

    private var label: some View {
        Text(verbatim: NetworkDropdownText.privateAddress)
            .sightType(.caption)
            .foregroundStyle(SightColor.ink2)
            .lineLimit(1)
            .fixedSize()
            .frameProbe("privateAddress.label")
    }

    /// The addresses, or the state's own look in their place.
    @ViewBuilder
    private func value(alignment: HorizontalAlignment) -> some View {
        switch state {
        case let .shown(addresses):
            VStack(alignment: alignment, spacing: 0) {
                ForEach(addresses.indices, id: \.self) { index in
                    // Observed text, shown as plain text and never as a format. Only an absurd length is cut, and
                    // from the middle, so both ends of an address stay readable.
                    Text(verbatim: addresses[index])
                        .sightType(.dataSmall)
                        .foregroundStyle(SightColor.ink)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .fixedSize(horizontal: alignment == .trailing, vertical: true)
                }
            }
            .frameProbe("privateAddress.value")
        case .none:
            ReadoutText(readout: VitalReadout(shown: .text(NetworkDropdownText.none), spoken: NetworkDropdownText.none))
                .frameProbe("privateAddress.value")
        case .notReadYet:
            PlaceholderBlock()
                .frame(height: TypeStyle.dataSmall.lineHeight)
                .frameProbe("privateAddress.value")
        case .unavailable:
            ReadoutText(readout: VitalReadout(shown: .word(VitalsText.unavailableShown), spoken: ""))
                .frameProbe("privateAddress.value")
        }
    }
}
