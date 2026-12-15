// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet
import SightPolicy

public extension Destination {
    /// Where a connection went, as the knowledge base recognized it from a host name tied to the address.
    ///
    /// `match` is what the knowledge base gave for `host` (`DestinationKnowledgeBase.lookUp`), and `host` must be its
    /// matched domain or a name under it; any other host is refused (`InputRefusal.hostNotInMatch`). The service is
    /// named by its entry (`ServiceName.init(service:)`), with the file's key and category; its owner is known, since
    /// the file names one for every service. A match through a shared domain, or any match when the public suffix
    /// list could not be read, says who serves the host and not whose content it is (destinations.md §6.4 and §6.5):
    /// it reads as the host, with no category and no owner, so the service is never stated as where it went. A name
    /// the program supplied is carried apart, as `claim`.
    init(recognized match: DestinationMatch, host: BoundName, claim: ClaimedName? = nil) throws(InputRefusal) {
        guard host.host.isWithin(match.matchedDomain) else { throw .hostNotInMatch }
        guard !match.isShared else {
            self.init(naming: .host(host), claim: claim, category: nil, ownerKnown: false)
            return
        }
        let key: ServiceKey
        let category: CategoryKey
        do throws(ModelRefusal) {
            key = try ServiceKey(match.service.key.rawValue)
            category = try CategoryKey(match.service.category.rawValue)
        } catch {
            throw .keyNotAllowed
        }
        self.init(
            naming: .service(key, name: ServiceName(service: match.service), host: .known(host)),
            claim: claim,
            category: category,
            ownerKnown: true
        )
    }
}
