// SPDX-License-Identifier: Apache-2.0

/// The table's string pool as a table holds it: the bytes of every string in one run, with nothing between them, and
/// for each string one word that packs where its bytes start, its kind and its length. A table holds its pool in these
/// two arrays whatever the number of strings, never in an allocation for each string (policy-engine §8.5).
///
/// Strings are added in the pool's order (`TableString.precedes`): by the decoder as it reads and checks them, and by
/// the compiler once it has sorted them. A record refers to a string by its place. `kind(_:)`, `length(_:)` and
/// `bytes(_:)` read a string from its word and allocate nothing; like an array's subscript, they take a place below
/// `count`, which the decoder checks for every reference before reading one. The encoder writes each string's kind
/// and length from its word, so a word that is wrong changes the bytes, and the decoder's last check, encoding what
/// it read again, refuses it (policy-engine §8.4, step 6).
struct TablePool: Equatable {
    /// The bytes of every string, one string after another.
    private(set) var run: [UInt8] = []

    /// One word for each string: where its bytes start in `run`, shifted by `startShift`; its kind's code in the three
    /// bits above the length; its length in the low byte.
    private var words: [UInt32] = []

    /// The pool's bytes once encoded: each string's bytes, kind and length. It is past the cap
    /// (`TableSection.strings.maximumCount`) once the pool has been given a string it could not hold, so the
    /// compiler's check of a table's size refuses a table made with it.
    private(set) var byteCount = 0

    /// Where a string's start begins in its word. A start below `1 << (32 - startShift)`, 2 MiB, fits; a pool holds
    /// at most 1 MiB with each string's kind and length.
    static let startShift: UInt32 = 11

    /// An empty pool.
    init() {}

    /// An empty pool with room reserved for `strings` strings of `bytes` bytes in all, before any is added.
    init(reservingStrings strings: Int, bytes: Int) {
        words.reserveCapacity(max(0, strings))
        run.reserveCapacity(max(0, bytes))
    }

    /// The pool of strings already in the pool's order.
    init(_ strings: some Collection<TableString>) {
        self.init(reservingStrings: strings.count, bytes: strings.reduce(0) { $0 + $1.bytes.count })
        for string in strings {
            append(string.kind, string.bytes)
        }
    }

    /// The number of strings.
    var count: Int {
        words.count
    }

    /// The kind of the string at `place`.
    func kind(_ place: Int) -> TableString.Kind {
        // Every word is made from a kind whose code fits the three bits (`TablePoolTests`), so the code is always one
        // and `.name` is never taken; a debug build stops if it is.
        guard let kind = TableString.Kind(rawValue: UInt8(truncatingIfNeeded: words[place] >> 8) & 0x07) else {
            assertionFailure("a pool's word holds no kind's code")
            return .name
        }
        return kind
    }

    /// The length of the string at `place`, 1 to 255.
    func length(_ place: Int) -> Int {
        Int(words[place] & 0xFF)
    }

    /// The bytes of the string at `place`: a view of the pool's run, not a copy.
    func bytes(_ place: Int) -> ArraySlice<UInt8> {
        run[bounds(place)]
    }

    /// Where the bytes of the string at `place` stand in `run`.
    func bounds(_ place: Int) -> Range<Int> {
        let word = words[place]
        let start = Int(word >> Self.startShift)
        return start ..< start + Int(word & 0xFF)
    }

    /// Adds a string after the last. A string of no bytes or of more than 255, or one that would take the pool past
    /// its cap, is not held, and the pool counts as past the cap from then on.
    mutating func append(_ kind: TableString.Kind, _ string: some Collection<UInt8>) {
        let length = string.count
        let cap = TableSection.strings.maximumCount
        byteCount += 2 + length
        guard (1 ... 255).contains(length), byteCount <= cap else {
            byteCount = max(byteCount, cap + 1)
            return
        }
        // Below the cap the run holds less than 1 MiB, so its count fits the start's bits.
        words.append(UInt32(run.count) << Self.startShift | UInt32(kind.rawValue) << 8 | UInt32(length))
        run.append(contentsOf: string)
    }
}
