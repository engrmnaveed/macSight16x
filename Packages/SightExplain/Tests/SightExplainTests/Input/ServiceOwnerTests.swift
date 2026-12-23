// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightExplain
import SightNet
import SightPolicy
import Testing

/// A destination carries the owner of the service it names, or says that none is known. That an owner is made only
/// from an entry of the knowledge base is `ConnectionInspectionTests`'.
struct ServiceOwnerTests {
    static func owner(of service: String) throws -> ServiceOwner {
        try ServiceOwner(validated: ObservedString("Example Owner"), of: ServiceKey(service))
    }

    @Test func `a service's owner reads as the reader validated it`() throws {
        let service = try #require(KnowledgeFixture.read().services.first)
        #expect(SentenceName(owner: ServiceOwner(service: service)).shown
            == SentenceName(validated: service.owner).shown)
    }

    @Test func `a recognized destination has its entry's owner, and one read through a shared domain has none`(
    ) throws {
        let base = try KnowledgeFixture.read()
        func destination(_ text: String) throws -> Destination {
            let match = try #require(try KnowledgeFixture.match(text, in: base))
            return try Destination(recognized: match, host: DestinationRecognizedTests.bound(text), in: base)
        }
        let own = try destination("api.code.example")
        #expect(own.owner?.text.untrusted == "Example Owner")
        #expect(own.ownerKnown)
        let shared = try destination("acme.pages.code-host.example")
        #expect(shared.owner == nil && !shared.ownerKnown)
        #expect(Destination.notKept.owner == nil && !Destination.notKept.ownerKnown)
    }

    @Test func `whether an owner is known follows from the owner given`() throws {
        let naming = try Places.service("svc-a").naming
        let owner = try Self.owner(of: "svc-a")
        let known = Destination(naming: naming, claim: nil, category: nil, owner: owner)
        #expect(known.ownerKnown && known.owner == owner)
        #expect(!Destination(naming: naming, claim: nil, category: nil, owner: nil).ownerKnown)
        // A maker that says only that it is known gives no owner.
        let unnamed = Destination(naming: naming, claim: nil, category: nil, ownerKnown: true)
        #expect(unnamed.ownerKnown && unnamed.owner == nil)
    }

    /// So no owner stands beside another service, a host, an address, this Mac or a place that is not kept.
    @Test func `the owner of another service, or of a place that is no service, is left out`() throws {
        let namings = try [
            Places.service("svc-b").naming, Places.host("files.drop.example").naming,
            Places.address(.ipv4(203, 0, 113, 7)).naming, Places.thisMac(5432).naming, .notKept,
        ]
        for naming in namings {
            let destination = try Destination(naming: naming, claim: nil, category: nil, owner: Self.owner(of: "svc-a"))
            #expect(destination.owner == nil && !destination.ownerKnown)
        }
    }

    /// The ledger takes the claim off a destination, and nothing else.
    @Test func `the ledger's entry keeps the owner and drops the claim`() throws {
        let claimed = try Destination(
            naming: Places.service("svc-a").naming,
            claim: Destination.ClaimedName(
                host: DestinationTests.host("other.example"),
                source: .tlsClientHello,
                mayBeCover: false
            ),
            category: .analytics,
            owner: Self.owner(of: "svc-a")
        )
        let entry = try Ledgers.only(Ledgers.day(of: [Record(Actors.app("app-a"), claimed)]))
        #expect(entry.destination.claim == nil)
        #expect(entry.destination.owner == claimed.owner && claimed.owner != nil)
        #expect(entry.destination.category == .analytics)
    }

    @Test func `an owner is never printed`() throws {
        let owner = try Self.owner(of: "svc-a")
        var dumped = ""
        dump(owner, to: &dumped)
        for text in ["\(owner)", String(reflecting: owner), dumped] {
            #expect(!text.contains("Example Owner") && !text.contains("svc-a"))
        }
    }
}
