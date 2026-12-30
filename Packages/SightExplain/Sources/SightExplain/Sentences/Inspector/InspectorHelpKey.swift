// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The words behind the connection inspector's "?" buttons (`WordsKey` says how they are looked up). The questions are
/// B10's own, the names its buttons are read by; every answer is a proposal, listed for the guide in
/// `docs/engineering/views.md` §15.7.
enum InspectorHelpKey: WordsKey {
    /// "What is a process?" (B10).
    case processQuestion
    /// "A program that is running, shown by the file it was started from." Proposal.
    case processAnswer
    /// "What is a PID?" (B10; screen-spec).
    case pidQuestion
    /// "The number macOS gives a program while it runs. Another program can have the same number later." Proposal.
    case pidAnswer
    /// "What does signed by mean?" (B10).
    case signedByQuestion
    /// "Who the program's signature names. It shows who made the program, not whether it is safe." Proposal.
    case signedByAnswer
    /// "What is a parent chain?" (B10).
    case parentChainQuestion
    /// "The program that started this one, then the one that started that, and so on." Proposal.
    case parentChainAnswer
    /// "What is a host?" (B10).
    case hostQuestion
    /// "The name of the computer at the other end. Sight shows only a name tied to the address." Proposal.
    case hostAnswer
    /// "How was this name learned?" (B10).
    case nameFromQuestion
    /// "Where Sight read the host's name. Connection means the connection itself carried it." Proposal.
    case nameFromAnswer
    /// "What are an address and a port?" (B10).
    case addressAndPortQuestion
    /// "The address is the other computer's number on the network. The port is which of its services was asked for."
    /// Proposal.
    case addressAndPortAnswer
    /// "What is an owner?" (B10).
    case ownerQuestion
    /// "Who runs the service, from the list of known services that comes with Sight." Proposal.
    case ownerAnswer
    /// "What does first seen mean?" (B10).
    case firstSeenQuestion
    /// "The first time Sight saw a connection to this destination. Sight doesn't know what happened before it was
    /// running, and doesn't count the apps on your list of browsers, unless an agent opened them." Proposal
    /// (`../decisions.md` #98).
    case firstSeenAnswer

    // swiftlint:disable:next cyclomatic_complexity function_body_length
    func resource(_: String, _: String, _: String, _: String) -> LocalizedStringResource {
        let question: StaticString = "The name of a '?' button in the connection inspector (16×)."
        let answer: StaticString = "What a '?' button in the connection inspector (16×) explains."
        return switch self {
        case .processQuestion: LocalizedStringResource("What is a process?", comment: question)
        case .processAnswer:
            LocalizedStringResource(
                "A program that is running, shown by the file it was started from.",
                comment: answer
            )
        case .pidQuestion: LocalizedStringResource("What is a PID?", comment: question)
        case .pidAnswer:
            LocalizedStringResource(
                "The number macOS gives a program while it runs. Another program can have the same number later.",
                comment: answer
            )
        case .signedByQuestion: LocalizedStringResource("What does signed by mean?", comment: question)
        case .signedByAnswer:
            LocalizedStringResource(
                "Who the program's signature names. It shows who made the program, not whether it is safe.",
                comment: answer
            )
        case .parentChainQuestion: LocalizedStringResource("What is a parent chain?", comment: question)
        case .parentChainAnswer:
            LocalizedStringResource(
                "The program that started this one, then the one that started that, and so on.",
                comment: answer
            )
        case .hostQuestion: LocalizedStringResource("What is a host?", comment: question)
        case .hostAnswer:
            LocalizedStringResource(
                "The name of the computer at the other end. Sight shows only a name tied to the address.",
                comment: answer
            )
        case .nameFromQuestion: LocalizedStringResource("How was this name learned?", comment: question)
        case .nameFromAnswer:
            LocalizedStringResource(
                "Where Sight read the host's name. Connection means the connection itself carried it.",
                comment: answer
            )
        case .addressAndPortQuestion:
            LocalizedStringResource("What are an address and a port?", comment: question)
        case .addressAndPortAnswer:
            LocalizedStringResource(
                """
                The address is the other computer's number on the network. \
                The port is which of its services was asked for.
                """,
                comment: answer
            )
        case .ownerQuestion: LocalizedStringResource("What is an owner?", comment: question)
        case .ownerAnswer:
            LocalizedStringResource(
                "Who runs the service, from the list of known services that comes with Sight.",
                comment: answer
            )
        case .firstSeenQuestion: LocalizedStringResource("What does first seen mean?", comment: question)
        case .firstSeenAnswer:
            LocalizedStringResource(
                """
                The first time Sight saw a connection to this destination. Sight doesn't know what happened before it \
                was running, and doesn't count the apps on your list of browsers, unless an agent opened them.
                """,
                comment: answer
            )
        }
    }
}
