// SPDX-License-Identifier: Apache-2.0

/// The bytes of a file source's read-ahead buffer, overwritten with zeros when the last source that holds them is
/// let go, so that nothing read from a file outlives its reader in memory the program still owns.
///
/// Sources share one storage after a copy and make their own before they change it (copy on write).
final class ReadAheadStorage: @unchecked Sendable {
    /// Why `@unchecked Sendable` is safe: a source changes the storage only when it holds the only reference to it
    /// (`isKnownUniquelyReferenced`), and makes a copy otherwise, so no two sources ever write to one storage, and a
    /// storage that is shared is only read. Each source is used by one task at a time, as any value being mutated is.
    var bytes: [UInt8]
    /// Told, when the storage is let go and has been zeroed, whether every byte is zero. A seam for tests only.
    private let released: (@Sendable (Bool) -> Void)?

    init(count: Int, released: (@Sendable (Bool) -> Void)? = nil) {
        bytes = [UInt8](repeating: 0, count: count)
        self.released = released
    }

    /// A storage of its own with the same bytes, for a source about to change what it shares.
    init(copying other: ReadAheadStorage) {
        bytes = other.bytes
        released = other.released
    }

    /// Overwrites `range` of the buffer with zeros.
    func zero(_ range: Range<Int>) {
        let clamped = range.clamped(to: bytes.indices)
        guard !clamped.isEmpty else { return }
        bytes.replaceSubrange(clamped, with: repeatElement(0, count: clamped.count))
    }

    deinit {
        zero(bytes.indices)
        released?(bytes.allSatisfy { $0 == 0 })
    }
}
