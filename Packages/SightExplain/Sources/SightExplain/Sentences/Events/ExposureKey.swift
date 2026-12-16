// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The words of an exposure (copy guide §3, Exposure; §2, "Listening on all interfaces" and "Listening on loopback"):
/// how far a program that listens can be reached from (`WordsKey` says how they are looked up).
///
/// Words from the guide say so; the rest are proposals, listed in `docs/engineering/views.md` §12.7.
enum ExposureKey: WordsKey {
    /// "OpenClaw accepts connections from any device on your network." (§3, Exposure).
    case anyDevice
    /// "Postgres accepts connections from this Mac only." Proposal, after §2's 1× words "this Mac only".
    case thisMacOnly
    /// "Postgres accepts connections." Proposal: how far it can be reached from is not known, so neither is said.
    case reachNotKnown
    /// "Open to network · port 8787" (§2, 4×).
    case openToNetworkOnPort
    /// "This Mac only · port 5432" (§2, 4×).
    case thisMacOnlyOnPort
    /// "Accepts connections · port 8787". Proposal.
    case acceptsOnPort
    /// "Open to network", with no port known. Proposal.
    case openToNetwork
    /// "This Mac only", with no port known. Proposal.
    case thisMacOnlyRow
    /// "Accepts connections", with neither known. Proposal.
    case accepts

    func resource(_ first: String, _: String, _: String, _: String) -> LocalizedStringResource {
        switch self {
        case .anyDevice:
            LocalizedStringResource(
                "\(first) accepts connections from any device on your network.",
                comment: "A program listens on every network it is on (1×). The argument is the program."
            )
        case .thisMacOnly:
            LocalizedStringResource(
                "\(first) accepts connections from this Mac only.",
                comment: "A program listens only for programs on this Mac (1×). The argument is the program."
            )
        case .reachNotKnown:
            LocalizedStringResource(
                "\(first) accepts connections.",
                comment: "A program listens, and from how far is not known (1×). The argument is the program."
            )
        case .openToNetworkOnPort:
            LocalizedStringResource(
                "Open to network · port \(first)",
                comment: "A row beside a program listening on every network (4×). The argument is a port number."
            )
        case .thisMacOnlyOnPort:
            LocalizedStringResource(
                "This Mac only · port \(first)",
                comment: "A row beside a program listening only for this Mac (4×). The argument is a port number."
            )
        case .acceptsOnPort:
            LocalizedStringResource(
                "Accepts connections · port \(first)",
                comment: "A row beside a listening program, its reach not known (4×). The argument is a port number."
            )
        case .openToNetwork:
            LocalizedStringResource("Open to network", comment: "A row: listens on every network, port not known (4×).")
        case .thisMacOnlyRow:
            LocalizedStringResource("This Mac only", comment: "A row: listens only for this Mac, port not known (4×).")
        case .accepts:
            LocalizedStringResource("Accepts connections", comment: "A row: listens, reach and port not known (4×).")
        }
    }
}
