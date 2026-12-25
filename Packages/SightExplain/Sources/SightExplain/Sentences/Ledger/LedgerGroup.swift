// SPDX-License-Identifier: Apache-2.0

import SightPolicy

/// The group a place's row is in, which B9's Category column names: the knowledge base's categories, this Mac, the
/// browsers, whose places are not kept, the other places that are not kept, and what the knowledge base does not
/// recognize.
///
/// The cases are in the order the page shows them in, which is the copy guide's (§5, "Destination categories") with
/// "This Mac", "Browsers" and "Not kept" before "Unrecognized". The guide's "Your own services" has no case: no
/// destination says it is one of the person's own yet.
public enum LedgerGroup: Sendable, Hashable, CaseIterable {
    case modelProviders
    case codeHosting
    case packageRegistries
    case documentation
    case messaging
    case analytics
    case contentDelivery
    /// A service the knowledge base recognizes, in a category this version has no word for. Its reader takes no such
    /// category today, so no row is in it.
    case otherServices
    /// This Mac itself: a class of address, not a category (copy guide §5).
    case thisMac
    /// Where the programs Sight knows to be browsers connected, and the sessions it treats as one, which it does not
    /// keep (`../decisions.md` #98).
    case browsers
    /// Where programs connected that could not be told from a browser in time, which is not kept either. Its words name
    /// no browser, since none of them is known to be one.
    case notKept
    /// A host or an address the knowledge base does not recognize, and every place of another account's, whose
    /// connections are shown with their address alone (`../decisions.md` #62 a).
    case unrecognized

    /// The group of a place.
    public init(_ entry: LedgerEntry) {
        guard entry.account == .person else {
            self = .unrecognized
            return
        }
        self = switch entry.destination.naming {
        case .service: entry.destination.category.flatMap { Self.byCategory[$0] } ?? .otherServices
        case .thisMac: .thisMac
        case .notKept: entry.destination.isOfBrowser ? .browsers : .notKept
        case .host, .address: .unrecognized
        }
    }

    /// The group's name, as the Category column says it: "Model providers", "This Mac", "Unrecognized".
    public var title: String {
        switch self {
        case .modelProviders: CategoryWord.modelProviders.text()
        case .codeHosting: CategoryWord.codeHosting.text()
        case .packageRegistries: CategoryWord.packageRegistries.text()
        case .documentation: CategoryWord.documentation.text()
        case .messaging: CategoryWord.messaging.text()
        case .analytics: CategoryWord.analytics.text()
        case .contentDelivery: CategoryWord.contentDelivery.text()
        case .otherServices: LedgerGroupKey.otherServices.text()
        case .thisMac: RowKey.thisMac.text()
        case .browsers: LedgerGroupKey.browsers.text()
        case .notKept: RowKey.notKept.text()
        case .unrecognized: CategoryWord.unrecognized.text()
        }
    }

    private static let byCategory: [CategoryKey: LedgerGroup] = [
        .modelProviders: .modelProviders, .codeHosting: .codeHosting, .packageRegistries: .packageRegistries,
        .documentation: .documentation, .messaging: .messaging, .analytics: .analytics,
        .contentDelivery: .contentDelivery,
    ]
}
