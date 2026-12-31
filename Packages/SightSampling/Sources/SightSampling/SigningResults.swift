// SPDX-License-Identifier: Apache-2.0

import SightCore

/// What the signing queue has found, as of one moment: a look takes both parts together, so that what it reports and
/// what it says is still to be asked never disagree.
public struct SigningResults: Sendable, Equatable {
    /// Whether every thread allowed for signatures is held by a check left behind.
    public var isPaused = false

    /// Every signature read so far, by process, each with the path it was read for.
    public var signatures: [ProcessKey: SignatureReading]

    /// The program of each process whose latest check could not read a signature.
    public var unreadable: [ProcessKey: SigningBook.Unreadable]

    /// Makes the results.
    public init(
        signatures: [ProcessKey: SignatureReading] = [:],
        unreadable: [ProcessKey: SigningBook.Unreadable] = [:]
    ) {
        self.signatures = signatures
        self.unreadable = unreadable
    }

    /// Takes them from what a book holds now.
    public init(_ book: SigningBook) {
        self.init(signatures: book.signatures, unreadable: book.unreadable)
    }
}
