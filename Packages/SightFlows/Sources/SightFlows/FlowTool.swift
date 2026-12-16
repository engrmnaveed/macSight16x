// SPDX-License-Identifier: Apache-2.0

/// Which program made a connection, when it is not the subject's own: the stored form of the reader's tool, whose name
/// is the process row's.
public enum FlowTool: Sendable, Hashable {
    /// The subject's own program made it.
    case subjectItself
    /// A program the subject ran made it, named by the connection's process's short name.
    case namedByProcess
    /// Which program made it is not known, and why.
    case notKnown(UnknownCode)

    /// 0 the subject itself, 1 named by the process, 2 not known (with its reason beside it).
    public var code: Int64 {
        switch self {
        case .subjectItself: 0
        case .namedByProcess: 1
        case .notKnown: 2
        }
    }

    /// The reason, for the store's reason column, or `nil` when the tool is known.
    public var unknownCode: UnknownCode? {
        switch self {
        case .subjectItself, .namedByProcess: nil
        case let .notKnown(code): code
        }
    }

    /// Reads a stored tool from its two columns, or refuses a code no case has, or a reason beside a known tool or
    /// none beside an unknown one.
    public init(code: Int64, unknownCode: Int64?) throws(FlowValueRefusal) {
        switch (code, unknownCode) {
        case (0, nil): self = .subjectItself
        case (1, nil): self = .namedByProcess
        case let (2, reason?): self = try .notKnown(UnknownCode(code: reason))
        case (0 ... 2, _): throw .valueAndReasonDisagree
        default: throw .unknownCode
        }
    }
}
