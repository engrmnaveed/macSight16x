// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The words of each signal (`DecisionSignal`), one key for each form (`WordsKey` says how they are looked up): a short
/// line in a list, as C1 and B10 have them, with no final stop.
///
/// Words from the copy guide or policy-engine §4 say so; the rest are proposals, listed in
/// `docs/engineering/views.md` §12.9. No key holds a name: a signal is about a connection whose host, program and
/// project stand in the connection's own line.
enum SignalKey: WordsKey {
    /// "An agent made it". Proposal: policy-engine §4 gives the signal no sentence ("context, not shown alone").
    case agentMadeIt
    /// "A bot made it". Proposal.
    case botMadeIt
    /// "New for this agent" (policy-engine §4). The argument is the actor (`NounKey.words(for:)`).
    case newForActor
    /// "May be new for this agent", where the history is not whole: some was left out to fit, or cannot be read.
    /// Proposal.
    case mayBeNewForActor
    /// "New: no app on this Mac other than a browser has contacted it before" (copy guide §8; policy-engine §4 has it
    /// with no "New:"). What browsers contact is kept nowhere, so nothing is said of them (decision #98).
    case newForMac
    /// "May be new for this Mac", where the history is not whole. Proposal.
    case mayBeNewForMac
    /// "This kind of service is often used to move data out" (policy-engine §4).
    case movesDataOut
    /// "It has no name, only an address" (policy-engine §4).
    case bareAddress
    /// "It has no name Sight can confirm, only an address" (copy guide §5), for an address none of whose names is tied
    /// to it: the program's own word, or a DNS answer.
    case onlyClaimedName
    /// "Sight doesn't recognize it" (policy-engine §4).
    case notRecognized
    /// "Sight can't tell whose it is", where Sight names a service for it and cannot tell that it is the service's own.
    /// Proposal.
    case ownerNotCertain
    /// "Upload: 1.2 MB, more than this agent usually sends to a new service" (copy guide §8; policy-engine §4): the
    /// usual is known and the history is whole.
    case uploadMoreThanUsual
    /// "Upload: 1.2 MB, more than this agent usually sends to a service that may be new to it", where the history is
    /// not whole. Proposal.
    case uploadMoreThanUsualUnseen
    /// "Upload: 12 MB, a large amount to send to a new service", for an upload over the size limit with no comparison
    /// said. Proposal: policy-engine §4's sentence says "more than usual" for both of its conditions.
    case uploadLarge
    /// "Upload: 12 MB, a large amount to send to a service that may be new to it". Proposal.
    case uploadLargeUnseen
    /// "Upload: 12 MB, a large amount to send", where nothing is said of the destination. Proposal.
    case uploadLargeAnywhere
    /// "Upload: 1.2 MB to a new service", for an upload under the size limit and not compared with a usual that is
    /// known. Proposal.
    case uploadToNew
    /// "Upload: 1.2 MB to a service that may be new to it". Proposal.
    case uploadToUnseen
    /// "12 seconds earlier it read your AWS credentials file" (copy guide §8; policy-engine §4).
    case readEarlier
    /// "A moment earlier it read your AWS credentials file", for a read less than a second before. Proposal: a length
    /// of time is never "0 seconds" (copy guide §7).
    case readJustBefore
    /// "Unusual port (8787)" (policy-engine §4).
    case unusualPort
    /// "It contacted 1 device on your network". Proposal: the singular of policy-engine §4's sentence.
    case oneDevice
    /// "It contacted 14 devices on your network" (policy-engine §4).
    case manyDevices
    /// "You were away" (policy-engine §4).
    case away
    /// "It's a model provider, which makes it look less unusual". Proposal: policy-engine §4 gives "(reduces score)".
    case lowersModelProvider
    /// "It's a code hosting service, which makes it look less unusual". Proposal.
    case lowersCodeHosting
    /// "It's a package registry, which makes it look less unusual". Proposal.
    case lowersPackageRegistry

    // swiftlint:disable:next cyclomatic_complexity function_body_length
    func resource(_ first: String, _ second: String, _: String, _: String) -> LocalizedStringResource {
        switch self {
        case .agentMadeIt:
            LocalizedStringResource("An agent made it", comment: "A signal, in a list of why a connection was held.")
        case .botMadeIt:
            LocalizedStringResource("A bot made it", comment: "A signal, in a list of why a connection was held.")
        case .newForActor:
            LocalizedStringResource(
                "New for \(first)",
                comment: "A signal. The argument is the actor: 'this agent', 'this bot', 'this app', 'macOS'."
            )
        case .mayBeNewForActor:
            LocalizedStringResource(
                "May be new for \(first)",
                comment: "A signal, where Sight's history is not whole. The argument is the actor, as above."
            )
        case .newForMac:
            LocalizedStringResource(
                "New: no app on this Mac other than a browser has contacted it before",
                comment: "A signal, in a list of why a connection was held."
            )
        case .mayBeNewForMac:
            LocalizedStringResource(
                "May be new for this Mac",
                comment: "A signal, where Sight's history is not whole."
            )
        case .movesDataOut:
            LocalizedStringResource(
                "This kind of service is often used to move data out",
                comment: "A signal, in a list of why a connection was held."
            )
        case .bareAddress:
            LocalizedStringResource(
                "It has no name, only an address",
                comment: "A signal, in a list of why a connection was held."
            )
        case .onlyClaimedName:
            LocalizedStringResource(
                "It has no name Sight can confirm, only an address",
                comment: "A signal, for an address with names that nothing ties to it, such as the program's own word."
            )
        case .notRecognized:
            LocalizedStringResource(
                "Sight doesn't recognize it",
                comment: "A signal, in a list of why a connection was held."
            )
        case .ownerNotCertain:
            LocalizedStringResource(
                "Sight can't tell whose it is",
                comment: "A signal: Sight knows a service by the name and can't tell if the name is that service's own."
            )
        case .uploadMoreThanUsual:
            LocalizedStringResource(
                "Upload: \(first), more than \(second) usually sends to a new service",
                comment: "A signal. Arguments: a size such as 1.2 MB, and the actor: 'this agent', 'this bot', 'macOS'."
            )
        case .uploadMoreThanUsualUnseen:
            LocalizedStringResource(
                "Upload: \(first), more than \(second) usually sends to a service that may be new to it",
                comment: "A signal, where Sight's history is not whole. Arguments: a size, and the actor."
            )
        case .uploadLarge:
            LocalizedStringResource(
                "Upload: \(first), a large amount to send to a new service",
                comment: "A signal for an upload over the size limit. The argument is a size such as 12 MB."
            )
        case .uploadLargeUnseen:
            LocalizedStringResource(
                "Upload: \(first), a large amount to send to a service that may be new to it",
                comment: "A signal for an upload over the size limit, where Sight's history is not whole."
            )
        case .uploadLargeAnywhere:
            LocalizedStringResource(
                "Upload: \(first), a large amount to send",
                comment: "A signal for an upload over the size limit, said of no destination in particular."
            )
        case .uploadToNew:
            LocalizedStringResource(
                "Upload: \(first) to a new service",
                comment: "A signal for an upload that is compared with nothing. The argument is a size."
            )
        case .uploadToUnseen:
            LocalizedStringResource(
                "Upload: \(first) to a service that may be new to it",
                comment: "A signal for an upload that is compared with nothing, where Sight's history is not whole."
            )
        case .readEarlier:
            LocalizedStringResource(
                "\(first) earlier it read \(second)",
                comment: "A signal. Arguments: a length of time such as 12 seconds, and what was read."
            )
        case .readJustBefore:
            LocalizedStringResource(
                "A moment earlier it read \(first)",
                comment: "A signal for a read less than a second before. The argument is what was read."
            )
        case .unusualPort:
            LocalizedStringResource(
                "Unusual port (\(first))",
                comment: "A signal. The argument is a port number, written as digits."
            )
        case .oneDevice:
            LocalizedStringResource(
                "It contacted \(first) device on your network",
                comment: "A signal, for exactly one device. The argument is the count."
            )
        case .manyDevices:
            LocalizedStringResource(
                "It contacted \(first) devices on your network",
                comment: "A signal. The argument is a count of devices."
            )
        case .away:
            LocalizedStringResource("You were away", comment: "A signal, in a list of why a connection was held.")
        case .lowersModelProvider:
            LocalizedStringResource(
                "It's a model provider, which makes it look less unusual",
                comment: "A signal that lowers what Sight makes of a connection."
            )
        case .lowersCodeHosting:
            LocalizedStringResource(
                "It's a code hosting service, which makes it look less unusual",
                comment: "A signal that lowers what Sight makes of a connection."
            )
        case .lowersPackageRegistry:
            LocalizedStringResource(
                "It's a package registry, which makes it look less unusual",
                comment: "A signal that lowers what Sight makes of a connection."
            )
        }
    }
}
