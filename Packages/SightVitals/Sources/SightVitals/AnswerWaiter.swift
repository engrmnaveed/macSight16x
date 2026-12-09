// SPDX-License-Identifier: Apache-2.0

/// What a refresh call asked the sources for.
enum SourceAskKind: Sendable {
    case capabilities
    case facts
}

/// A refresh call waiting for its requests: of which kind, and by source, the number of the request that will
/// answer it.
struct AnswerWaiter {
    let kind: SourceAskKind
    let wanted: [MetricSourceID: Int]
    let continuation: CheckedContinuation<Void, Never>
}
