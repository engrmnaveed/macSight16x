// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightUI
import SwiftUI
import Testing

/// What VoiceOver reads for the parts of the network dropdown that are put together from more than one piece (copy
/// guide §5), pinned word for word. The rates are read in words, exactly, in every case. Whether a view attaches each
/// one is checked in the accessibility pass (M1-17).
@MainActor
struct NetworkDropdownSpokenTests {
    private let formatter = VitalsFixture.formatter

    private func rates(received: VitalMetric, sent: VitalMetric) -> DropdownRates {
        NetworkDropdownSamples.dropdown(ports: .known([]), received: received, sent: sent).rates(formatter)
    }

    private func rate(_ value: Double) -> VitalMetric {
        VitalsFixture.metric(.bytesPerSecond, VitalsFixture.flat(value))
    }

    // MARK: Header

    /// One heading: the name, then both rates in words as two sentences, and the second line when there is one.
    private func header(of model: NetworkDropdown) -> SpokenElement {
        NetworkDropdownSpoken.header(VitalsText.network, rates: model.rates(formatter), detail: model.detail())
    }

    @Test func `the header reads its name and both rates`() {
        #expect(header(of: NetworkDropdownSamples.network) == SpokenElement(
            label: "Network",
            value: "Received, 4.2 megabytes per second. Sent, 310 kilobytes per second."
        ))
    }

    @Test func `the header says Offline as its own sentence`() {
        let model = NetworkDropdownSamples.dropdown(ports: .known([]), isOffline: true)
        #expect(header(of: model) == SpokenElement(
            label: "Network",
            value: "Received, 4.2 megabytes per second. Sent, 310 kilobytes per second. Offline."
        ))
    }

    /// A small rate is read in bytes, not in the compact form the tiles show.
    @Test func `a small rate is read exactly`() {
        let value = NetworkDropdownSpoken.header(
            VitalsText.network,
            rates: rates(received: rate(0), sent: rate(512)),
            detail: nil
        ).value
        #expect(value == "Received, 0 bytes per second. Sent, 512 bytes per second.")
    }

    /// Both rates in the same state without a value say it once, as the network tile does. Like every other part of the
    /// header's value it is a sentence, so it ends in a full stop that VoiceOver does not speak.
    @Test func `a state both rates share is read once`() {
        let notRead = VitalMetric(unit: .bytesPerSecond, availability: .notAnsweredYet, series: .empty)
        let shared = rates(received: notRead, sent: notRead)
        #expect(NetworkDropdownSpoken.header(VitalsText.network, rates: shared, detail: nil)
            == SpokenElement(label: "Network", value: "not read yet."))
        #expect(NetworkDropdownSpoken.header(VitalsText.network, rates: shared, detail: DropdownDetail("Offline")).value
            == "not read yet. Offline.")
    }

    /// Each state has its own words: a rate that cannot be right is not "no reading" and neither is zero.
    @Test func `each state reads in its own words`() {
        let notRead = VitalMetric(unit: .bytesPerSecond, availability: .notAnsweredYet, series: .empty)
        let noAccess = VitalMetric(unit: .bytesPerSecond, availability: .unavailable(.needsMoreAccess), series: .empty)
        let inGap = VitalMetric(unit: .bytesPerSecond, availability: .available, series: VitalSeries(
            readInterval: 1,
            points: (0 ... 50).map { VitalsFixture.point(TimeInterval($0), 1000) },
            gaps: [VitalsFixture.gap(55, 60)]
        ))
        let header = { (received: VitalMetric, sent: VitalMetric) in
            NetworkDropdownSpoken.header(VitalsText.network, rates: rates(received: received, sent: sent), detail: nil)
                .value
        }
        #expect(header(rate(-1), rate(310_000)) == "Received, no valid reading. Sent, 310 kilobytes per second.")
        #expect(header(rate(4_200_000), notRead) == "Received, 4.2 megabytes per second. Sent, not read yet.")
        #expect(header(inGap, rate(310_000)) == "Received, no reading right now. Sent, 310 kilobytes per second.")
        #expect(header(noAccess, rate(0)) == "Received, not available without more access. Sent, 0 bytes per second.")
        #expect(header(notRead, noAccess) == "Received, not read yet. Sent, not available without more access.")
    }

    /// The help tag gives only the cause a source gave, once per distinct cause.
    @Test func `the help tag gives the cause once`() {
        let access = VitalMetric(unit: .bytesPerSecond, availability: .unavailable(.needsMoreAccess), series: .empty)
        let other = VitalMetric(unit: .bytesPerSecond, availability: .unavailable(.notOnThisMac), series: .empty)
        let help = { (received: VitalMetric, sent: VitalMetric) in
            NetworkDropdownSpoken.help(rates(received: received, sent: sent))
        }
        #expect(help(access, access) == "Not available without more access.")
        #expect(help(access, other) == "Not available on this Mac. Not available without more access.")
        #expect(help(access, rate(0)) == "Not available without more access.")
        #expect(help(rate(0), rate(0)) == nil)
        #expect(help(rate(-1), rate(0)) == nil, "a value that cannot be right has no cause to give")
    }

    /// The scaffold gives the header the help tag and the spoken words of its value, whether that is one figure in
    /// `stat` (A7a, A7b) or the pair of rates: a change of the scaffold that drops one of them fails here.
    @Test func `the scaffold's header keeps the help tag and the words of its value`() {
        let noHardware = VitalMetric(unit: .fraction, availability: .unavailable(.notOnThisMac), series: .empty)
        let readout = { (metric: VitalMetric) in
            VitalReadout(metric: metric, window: VitalsFixture.window, scale: .fraction, formatter: formatter)
        }
        let (without, with) = (readout(VitalsFixture.metric(.fraction, VitalsFixture.flat(0.23))), readout(noHardware))
        #expect(with.help == "Not available on this Mac.")
        #expect(without.help == nil)

        for value in [without, with] {
            let stat = DropdownScaffold(title: "CPU", detail: nil, readout: value, onBack: nil, onOpenSystem: nil) {
                EmptyView()
            }
            #expect(stat.headerHelp == value.help)
            #expect(stat.headerSpoken == DropdownSpoken.header("CPU", readout: value, detail: nil))
            let rates = DropdownRates(received: value, sent: without)
            let pair = DropdownScaffold(title: "Network", detail: nil, rates: rates, onBack: nil, onOpenSystem: nil) {
                EmptyView()
            }
            #expect(pair.headerHelp == value.help)
            #expect(pair.headerSpoken == NetworkDropdownSpoken.header("Network", rates: rates, detail: nil))
        }
        let stat = DropdownScaffold(title: "CPU", detail: nil, readout: with, onBack: nil, onOpenSystem: nil) {
            EmptyView()
        }
        #expect(stat.headerSpoken == SpokenElement(label: "CPU", value: "not available on this Mac"))
    }

    // MARK: The chart

    @Test func `the chart reads each series now and its highest point`() {
        let model = NetworkDropdownSamples.network
        let series = [
            ChartSeries(label: NetworkDropdownText.received, metric: model.received, line: .solid),
            ChartSeries(label: NetworkDropdownText.sent, metric: model.sent, line: .dashed),
        ]
        #expect(VitalChart.spoken(series, window: model.window, formatter: formatter)
            == "Received, 4.2 megabytes per second, highest 7.0 megabytes per second at 9:14\u{202F}AM. "
            + "Sent, 310 kilobytes per second, highest 889 kilobytes per second at 9:37\u{202F}AM.")
        #expect(DropdownText.chart(VitalsText.network, span: model.span) == "Network, last hour")
    }

    // MARK: The private address

    @Test func `the private address reads its label and its addresses`() {
        let spoken = { (state: NetworkDropdown.PrivateAddress) in NetworkDropdownSpoken.privateAddress(state) }
        #expect(spoken(.shown(["192.168.1.24"])) == SpokenElement(label: "Private address", value: "192.168.1.24"))
        #expect(spoken(.shown(["192.168.1.24", "2001:db8::7"]))
            == SpokenElement(label: "Private address", value: "192.168.1.24, 2001:db8::7"))
        #expect(spoken(.none) == SpokenElement(label: "Private address", value: "None"))
        #expect(spoken(.notReadYet) == SpokenElement(label: "Private address", value: "not read yet"))
        #expect(spoken(.unavailable) == SpokenElement(label: "Private address", value: "not available"))
    }

    // MARK: The words

    /// The fixed words, pinned. The sentence is the one System's network panel says in the same place, said once.
    @Test func `the fixed words are the proposed ones`() {
        #expect(NetworkDropdownText.received == "Received")
        #expect(NetworkDropdownText.sent == "Sent")
        #expect(NetworkDropdownText.privateAddress == "Private address")
        #expect(NetworkDropdownText.none == "None")
        #expect(NetworkDropdownText.offline == "Offline")
        #expect(NetworkDropdownText.noUsers == "Sight can't see yet how much each app sends or receives.")
        #expect(NetworkDropdownText.noUsers == SystemText.networkNoUsers)
    }
}
