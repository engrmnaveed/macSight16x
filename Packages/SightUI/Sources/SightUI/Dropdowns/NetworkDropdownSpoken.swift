// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// What VoiceOver reads for the parts of the network dropdown that are put together from more than one piece (copy
/// guide §5).
///
/// The view attaches these and composes nothing itself, so every spoken label, value and hint is pinned by a test that
/// calls the function. Whether a view attaches the right one is checked in the accessibility pass (M1-17). The arrows
/// are drawn and never read: the words say which way the data goes.
enum NetworkDropdownSpoken {
    // MARK: Header

    /// The header as one heading: the name, then both rates as two sentences, and the second line as a third.
    /// "Network", "Received, 4.2 megabytes per second. Sent, 310 kilobytes per second. Offline." Both rates in the same
    /// state without a value say it once, as the network tile does ("not read yet").
    static func header(_ title: String, rates: DropdownRates, detail: DropdownDetail?) -> SpokenElement {
        let phrases = if rates.received.hasValue || rates.sent.hasValue || rates.received.spoken != rates.sent.spoken {
            [
                VitalsText.listing([NetworkDropdownText.received, rates.received.spoken]),
                VitalsText.listing([NetworkDropdownText.sent, rates.sent.spoken]),
            ]
        } else {
            [rates.received.spoken]
        }
        return SpokenElement(label: title, value: VitalsText.sentences(phrases + (detail.map { [$0.spoken] } ?? [])))
    }

    /// The header's help tag: why a rate has no value, when a source gave a cause, each cause once.
    static func help(_ rates: DropdownRates) -> String? {
        let helps = [rates.received.help, rates.sent.help].compactMap(\.self)
        return helps.isEmpty ? nil : Array(Set(helps)).sorted().joined(separator: " ")
    }

    // MARK: The private address

    /// The row: "Private address", then its addresses ("192.168.1.24, 2001:db8::7"), or the state in their place.
    static func privateAddress(_ state: NetworkDropdown.PrivateAddress) -> SpokenElement {
        let value = switch state {
        case let .shown(addresses): VitalsText.listing(addresses)
        case .none: NetworkDropdownText.none
        case .notReadYet: VitalsText.notReadYetSpoken
        case .unavailable: VitalsText.unavailableSpoken(nil)
        }
        return SpokenElement(label: NetworkDropdownText.privateAddress, value: value)
    }
}
