// SPDX-License-Identifier: Apache-2.0

/// What a "?" of the connection inspector asks and answers (B10): one for each field the frame draws a "?" beside, of
/// the sections shown without capture.
public enum InspectorHelp: Sendable, Hashable, CaseIterable {
    case process
    case pid
    case signedBy
    case parentChain
    case host
    case nameFrom
    case addressAndPort
    case owner
    case firstSeen

    /// The question, which is the button's name for VoiceOver: "What is a PID?".
    public var question: String {
        keys.question.text()
    }

    /// The answer the button shows.
    public var answer: String {
        keys.answer.text()
    }

    private var keys: (question: InspectorHelpKey, answer: InspectorHelpKey) {
        switch self {
        case .process: (.processQuestion, .processAnswer)
        case .pid: (.pidQuestion, .pidAnswer)
        case .signedBy: (.signedByQuestion, .signedByAnswer)
        case .parentChain: (.parentChainQuestion, .parentChainAnswer)
        case .host: (.hostQuestion, .hostAnswer)
        case .nameFrom: (.nameFromQuestion, .nameFromAnswer)
        case .addressAndPort: (.addressAndPortQuestion, .addressAndPortAnswer)
        case .owner: (.ownerQuestion, .ownerAnswer)
        case .firstSeen: (.firstSeenQuestion, .firstSeenAnswer)
        }
    }
}
