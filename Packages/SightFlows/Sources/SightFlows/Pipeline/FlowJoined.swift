// SPDX-License-Identifier: Apache-2.0

/// Whom an answer gives connections to, and whose their rows are by it. It is made once for all those it is the same
/// for, so that they hold one owner between them.
struct FlowJoined: Sendable {
    let attribution: FlowAttribution
    let owner: FlowOwner

    init(_ attribution: FlowAttribution) {
        self.attribution = attribution
        owner = FlowOwner(attribution)
    }
}

extension FlowJoined: RedactedPrinting {
    /// A fixed placeholder. Paths and names are never printed.
    static let placeholder = "<joined>"
}
