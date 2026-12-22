// SPDX-License-Identifier: Apache-2.0

import SightCore

/// What makes two records one review item: the same subject and destination, whatever kind of reason each was held for,
/// read from what may be stored. So every flow of a browser has one key, which says nothing of where any went, and it
/// is never the key of its app's own flows.
struct ReviewKey: Sendable, Hashable {
    /// Who opened the flows.
    let subject: HoldSubject

    /// Where they went, or `nil` if that was not kept.
    let target: HoldTarget?

    /// Reads the key of a record, or `nil` if nothing says that another one is the same: a program with no known
    /// process.
    init?(_ record: HoldRecord) {
        guard let subject = HoldSubject(record.actor, process: record.process) else { return nil }
        self.subject = subject
        target = record.reach?.target
    }
}
