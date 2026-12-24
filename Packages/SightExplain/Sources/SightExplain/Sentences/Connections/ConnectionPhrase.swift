// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The words a connection's sentence puts in its slots: its lead, where it went, and an amount it does not know in
/// full (`WordsKey` says how they are looked up). Names joined together are `JoinPhrase`'s.
///
/// Words from the copy guide or a frame say so; the rest are proposals, listed for the guide.
enum ConnectionPhrase: WordsKey {
    /// "New:", the lead of a first contact (copy guide §3, New).
    case leadNew
    /// "Held:", the lead of a held line (§3, Held).
    case leadHeld
    /// "Stopped:", the lead of a stopped line (§3, Stopped; Held, then kept stopped).
    case leadStopped
    /// "an address Sight doesn't recognize (203.0.113.42)": an address with no name, or a host that is not a name a
    /// person could tell an owner by (§2, Destination host; §3, Stopped).
    case addressNotRecognized
    /// "an address Sight can't name yet (198.51.100.10)": an address where names are not covered at all. Proposal
    /// (plan part 5).
    case addressNotNamedYet
    /// "an address on a local network (169.254.7.12)": a link-local address (`LocalNetwork.linkLocal`). Proposal. It
    /// never says "a device" or "your": the address may be this Mac's own, or a virtual machine's on it.
    case addressOnLocalNetwork
    /// "an address on a private network (192.168.1.20)": a private address (`LocalNetwork.privateUse`). Proposal. It
    /// never says "your", "home" or "nearby": the network may be a VPN's, or a virtual machine's on this Mac.
    case addressOnPrivateNetwork
    /// "an address", at 4×, where the row's Destination column shows it (B4). Also, at every depth, a destination that
    /// is not kept (`../decisions.md` #98), where the words cannot stand without one: a stand-in until the guide has a
    /// sentence for it (`docs/engineering/views.md` §12.10).
    case anAddress
    /// "Postgres on this Mac" (copy guide §8, Claude Code's services).
    case onThisMac
    /// "a program on this Mac", for an address of this Mac with no name known for its port. Proposal: the guide's §2
    /// does not call local things a service.
    case programOnThisMac
    /// "data", for an amount Sight does not know (plan part 3, "tried to send data to"). Proposal.
    case data
    /// "at least 1.2 MB", for an amount a gap may have left short, from 4×. Proposal (plan part 5).
    case atLeast

    // One case for each phrase.
    // swiftlint:disable:next cyclomatic_complexity
    func resource(_ first: String, _: String, _: String, _: String) -> LocalizedStringResource {
        switch self {
        case .leadNew:
            LocalizedStringResource("New:", comment: "The lead of a timeline line about a first contact.")
        case .leadHeld:
            LocalizedStringResource("Held:", comment: "The lead of a timeline line about a held connection.")
        case .leadStopped:
            LocalizedStringResource("Stopped:", comment: "The lead of a timeline line about a stopped connection.")
        case .addressNotRecognized:
            LocalizedStringResource(
                "an address Sight doesn't recognize (\(first))",
                comment: "Where a connection went, when Sight has no name for it. The argument is the address or host."
            )
        case .addressNotNamedYet:
            LocalizedStringResource(
                "an address Sight can't name yet (\(first))",
                comment: "Where a connection went, when names are not available at all. The argument is the address."
            )
        case .addressOnLocalNetwork:
            LocalizedStringResource(
                "an address on a local network (\(first))",
                comment: "Where a connection went: a link-local address, maybe this Mac's. The argument is the address."
            )
        case .addressOnPrivateNetwork:
            LocalizedStringResource(
                "an address on a private network (\(first))",
                comment: "Where a connection went: a private address, perhaps a VPN's. The argument is the address."
            )
        case .anAddress:
            LocalizedStringResource(
                "an address",
                comment: "Where a connection went, in a row that shows the address, or when Sight doesn't keep where."
            )
        case .onThisMac:
            LocalizedStringResource(
                "\(first) on this Mac",
                comment: "A connection to this Mac itself. The argument is the name of what listens there."
            )
        case .programOnThisMac:
            LocalizedStringResource(
                "a program on this Mac",
                comment: "A connection to this Mac itself, when Sight has no name for what listens there."
            )
        case .data:
            LocalizedStringResource("data", comment: "An amount Sight does not know, as in 'tried to send data'.")
        case .atLeast:
            LocalizedStringResource(
                "at least \(first)",
                comment: "An amount that may be short of the whole. The argument is '1.2 MB', '9 services' or a count."
            )
        }
    }
}
