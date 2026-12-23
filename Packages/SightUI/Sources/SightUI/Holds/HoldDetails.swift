// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// What "Show details" opens under the footer (C1: "opens a compact B10"; views.md §12.13): the whole host, the address
/// and port, every port, what decided it with each signal's strength as a word, and how long a lasting answer lasts.
///
/// They take no more than `HoldLayout.detailsMaximum` and scroll inside it. They are under everything else, so opening
/// them moves nothing.
struct HoldDetails: View {
    let prompt: HoldPromptContent

    private var details: HoldPromptDetails {
        prompt.details
    }

    var body: some View {
        VStack(spacing: 0) {
            HairlineDivider()
            ActivityHeightCap(maximum: HoldLayout.detailsMaximum) {
                ViewThatFits(in: .vertical) {
                    facts
                    ScrollView(.vertical) { facts }
                }
            }
        }
        .frameProbe("details")
    }

    private var facts: some View {
        VStack(alignment: .leading, spacing: HoldLayout.factGap) {
            ForEach(details.facts) { fact in
                HoldFact(label: fact.label, probe: "details.\(fact.id)") {
                    ForEach(Array(fact.lines.enumerated()), id: \.offset) { _, line in
                        Text(line.text.text)
                            .sightType(ActivityStyle.cell(line.style))
                            .foregroundStyle(line.isKnown ? SightColor.ink : SightColor.ink2)
                            .fixedSize(horizontal: false, vertical: true)
                        if let note = line.note {
                            HoldLine(text: note)
                        }
                    }
                }
                .spoken(ConnectionsSpoken.fact(fact))
            }
            if let ports = details.ports {
                HoldLine(text: ports)
                    .accessibilityLabel(ports.spoken)
                    .padding(.leading, HoldLayout.labelColumn + HoldLayout.labelGap)
                    .frameProbe("details.ports")
            }
            if details.reason != nil || !details.signals.isEmpty {
                decision
            }
            ForEach(prompt.choices, id: \.answer) { choice in
                if let detail = choice.detail {
                    HoldFact(label: choice.label.spoken, probe: "details.\(choice.answer)") {
                        HoldLine(text: detail)
                    }
                    .spoken(HoldPromptSpoken.detail(choice, detail))
                }
            }
        }
        .padding(HoldLayout.detailsInsets)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var decision: some View {
        HoldFact(label: HoldPromptText.decision, probe: "details.decision") {
            if let reason = details.reason {
                HoldLine(text: reason)
                    .frameProbe("details.reason")
            }
            ForEach(Array(details.signals.enumerated()), id: \.offset) { place, signal in
                HStack(alignment: .top, spacing: HoldLayout.labelGap) {
                    HoldLine(text: signal.text)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if let strength = signal.strength {
                        Text(verbatim: strength)
                            .sightType(.caption)
                            .foregroundStyle(SightColor.ink)
                            .fixedSize()
                    }
                }
                .frameProbe("details.signal.\(place)")
            }
        }
        .spoken(HoldPromptSpoken.decision(details))
    }
}
