// SPDX-License-Identifier: Apache-2.0

/// What was noticed about a flow and what becomes of it. Made by `PolicyEvaluator.evaluate(_:facts:at:)`.
public struct Evaluation: Sendable, Codable, Hashable {
    /// What was noticed.
    public let signals: FlowSignals

    /// What becomes of the flow, and why.
    public let decision: Decision
}
