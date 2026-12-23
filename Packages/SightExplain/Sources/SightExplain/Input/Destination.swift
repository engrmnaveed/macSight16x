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

    /// Who runs it, as the knowledge base names them, or `nil`: for a destination with no known owner, and for one
    /// whose maker said that the owner is known and not who it is, which shows no owner and never "Owner not known".
    public let owner: ServiceOwner?

    /// The destination that stands for every one that is not kept: no name, claim, category or owner. A connection is
    /// refused with any other whose naming says it is not kept (`ConnectionActivity`).
    public static let notKept = Destination(naming: .notKept, claim: nil, category: nil, ownerKnown: false)

    /// Makes a destination, without who its owner is.
    public init(naming: Naming, claim: ClaimedName?, category: CategoryKey?, ownerKnown: Bool) {
        self.init(naming: naming, claim: claim, category: category, ownerKnown: ownerKnown, owner: nil)
    }

    /// Makes a destination with the owner the knowledge base names, which is then known, or with none known.
    ///
    /// The owner of another service is not its owner, and a destination that names no service has none
    /// (`ServiceOwner.isOwner(of:)`): such a one is left out, and none is known.
    public init(naming: Naming, claim: ClaimedName?, category: CategoryKey?, owner: ServiceOwner?) {
        let named = Destination(naming: naming, claim: claim, category: category, ownerKnown: true)
        let own = owner.flatMap { $0.isOwner(of: named) ? $0 : nil }
        self.init(naming: naming, claim: claim, category: category, ownerKnown: own != nil, owner: own)
    }

    private init(
        naming: Naming,
        claim: ClaimedName?,
        category: CategoryKey?,
        ownerKnown: Bool,
        owner: ServiceOwner?
    ) {
        self.naming = naming
        self.claim = claim
        self.category = category
        self.ownerKnown = ownerKnown
        self.owner = owner
    }

    /// The same destination named by `naming`, without a name the program only claimed.
    func withoutClaim(named naming: Naming) -> Destination {
        Destination(naming: naming, claim: nil, category: category, ownerKnown: ownerKnown, owner: owner)
    }
}

extension Destination: PlaceholderPrinting {
    /// A fixed placeholder. The host and the address are never printed.
    public static let placeholder = "<destination>"
}
