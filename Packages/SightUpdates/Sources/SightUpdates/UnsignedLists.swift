// SPDX-License-Identifier: Apache-2.0

/// For how long no list of versions has been signed, as this run of Sight saw it, and whether one may be read by now
/// all the same (docs/engineering/updates.md §3.2).
///
/// The library has a way back for an app whose maintainer has lost the update key: once no list was signed for 20 days,
/// it reads one that is not. It takes the first of those days from the app's preferences, where any program of the
/// person's can write an early one. So Sight counts the 20 days itself as well. **Nothing here is ever stored**: it is
/// in memory, and by a clock that does not move when the time of this Mac is set.
struct UnsignedLists {
    /// How long none may have been signed before one that is not may be read. The library waits as long.
    static let wait = Duration.seconds(20 * 24 * 3600)

    /// When the first one came that was not signed, with no signed one since.
    private var first: ContinuousClock.Instant?

    /// Notes a list that is not signed, or was changed, and says whether it may be read.
    @discardableResult
    mutating func sawUnsigned(at now: ContinuousClock.Instant) -> Bool {
        let first = first ?? now
        self.first = first
        return first.duration(to: now) >= Self.wait
    }

    /// Notes a list that is signed. The wait begins anew with the next one that is not.
    mutating func sawSigned() {
        first = nil
    }
}
