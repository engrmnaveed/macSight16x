// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet
import SightPolicy

/// Who runs a service, as the destination knowledge base says once its reader validated it, with the service it is of.
///
/// It is to an owner what `ServiceName` is to a name: the one public way to make one takes an entry of the knowledge
/// base (`DestinationService`), which only its reader makes, so no caller can pass text that no reader checked, and
/// nothing a connection supplied is ever an owner. It carries its service's key, so that an owner cannot be put beside
/// another service (`isOwner(of:)`).
///
/// It is not `Codable`: decoding would make an owner from any text.
public struct ServiceOwner: Sendable, Equatable {
    /// The owner, which the reader validated. Untrusted until a `SentenceName` is made of it.
    let text: ObservedString

    /// The key of the service it owns, as the file writes it.
    private let service: String

    /// The owner of a service the knowledge base's reader read from its file.
    public init(service: DestinationService) {
        text = service.owner
        self.service = service.key.rawValue
    }

    /// Wraps an owner the knowledge base's reader validated. Internal, so that only this package's tests use it.
    init(validated text: ObservedString, of service: ServiceKey) {
        self.text = text
        self.service = service.rawValue
    }

    /// Whether it is the owner of the service a destination names. A destination named otherwise has no owner.
    func isOwner(of destination: Destination) -> Bool {
        guard destination.ownerKnown, case let .service(key, _, _) = destination.naming else { return false }
        return key.rawValue == service
    }
}

extension ServiceOwner: PlaceholderPrinting {
    /// A fixed placeholder. The owner is never printed.
    public static let placeholder = "<service owner>"
}
