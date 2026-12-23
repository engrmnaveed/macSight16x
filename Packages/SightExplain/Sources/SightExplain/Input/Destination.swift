// SPDX-License-Identifier: Apache-2.0

import SightPolicy

/// Where a connection went, as a sentence may name it.
///
/// An actor and a destination are separate types, so a host cannot be passed where an actor goes. A destination holds
/// no `SentenceName`, which is made only when a sentence is built. How it reads follows the copy guide (§2): a
/// recognized service reads as the service, an unrecognized host with a name tied to its address reads as the host, and
/// anything else reads as "an address Sight doesn't recognize" with the address. The destination of a browser, or of a
/// program that could not be told from one in time, is not kept (`Naming.notKept`), and no sentence says where it was.
///
/// A name the connecting program supplied (a TLS server name, a DNS answer, by `NameBinding`) is never the
/// destination's name, in any class of line: a program can name any service it likes (policy-engine §3.1). It is
/// carried apart as `claim`, which the type system keeps out of `naming`: `Naming` takes a name only as a `BoundName`,
/// which refuses a claimed source.
///
/// It is not `Codable`: a destination is made again from each ticket's own records and is neither stored nor sent.
public struct Destination: Sendable, Equatable {
    /// How the destination is named.
    public let naming: Naming

    /// A name the program supplied for it, which nothing ties to the address, or `nil` when it supplied none. A
    /// sentence may show it from 4× as a claim, never as where the connection went.
    public let claim: ClaimedName?

    /// The knowledge base's category for it, or `nil` when it has none, as an unrecognized destination does.
    public let category: CategoryKey?

    /// Whether the knowledge base names an owner for it. A service with no known owner shows "Owner not known" (B9).
    public let ownerKnown: Bool

    /// The destination that stands for every one that is not kept: no name, claim, category or owner. A connection is
    /// refused with any other whose naming says it is not kept (`ConnectionActivity`).
    public static let notKept = Destination(naming: .notKept, claim: nil, category: nil, ownerKnown: false)

    /// Makes a destination.
    public init(naming: Naming, claim: ClaimedName?, category: CategoryKey?, ownerKnown: Bool) {
        self.naming = naming
        self.claim = claim
        self.category = category
        self.ownerKnown = ownerKnown
    }
}

extension Destination: PlaceholderPrinting {
    /// A fixed placeholder. The host and the address are never printed.
    public static let placeholder = "<destination>"
}
