// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightNet
import SightPolicy

/// The destination categories as the copy guide names them (§5, "Destination categories"), and what is said in their
/// place of a destination Sight does not recognize (`WordsKey` says how they are looked up).
///
/// "This Mac only", which is a class of address and no category, is `ExposureKey.thisMacOnlyRow`'s: one English text
/// has one key. "Your own services" has none yet: it comes from the person's own label (M2-22).
enum CategoryWord: WordsKey {
    /// "Model providers" (copy guide §5; B9).
    case modelProviders
    /// "Code hosting" (copy guide §5; B9).
    case codeHosting
    /// "Package registries" (copy guide §5; B9).
    case packageRegistries
    /// "Documentation" (copy guide §5).
    case documentation
    /// "Messaging" (copy guide §5; B9).
    case messaging
    /// "Analytics" (copy guide §5; B9).
    case analytics
    /// "Content delivery" (copy guide §5).
    case contentDelivery
    /// "Unrecognized" (copy guide §5; B9, B10).
    case unrecognized

    /// The word for a category, or `nil` for a key the knowledge base's file cannot place a service in.
    init?(_ category: CategoryKey) {
        guard let known = DestinationCategory(rawValue: category.rawValue) else { return nil }
        self = switch known {
        case .modelProviders: .modelProviders
        case .codeHosting: .codeHosting
        case .packageRegistries: .packageRegistries
        case .documentation: .documentation
        case .messaging: .messaging
        case .analytics: .analytics
        case .contentDelivery: .contentDelivery
        }
    }

    func resource(_: String, _: String, _: String, _: String) -> LocalizedStringResource {
        let comment: StaticString = "What kind of service a destination is."
        return switch self {
        case .modelProviders: LocalizedStringResource("Model providers", comment: comment)
        case .codeHosting: LocalizedStringResource("Code hosting", comment: comment)
        case .packageRegistries: LocalizedStringResource("Package registries", comment: comment)
        case .documentation: LocalizedStringResource("Documentation", comment: comment)
        case .messaging: LocalizedStringResource("Messaging", comment: comment)
        case .analytics: LocalizedStringResource("Analytics", comment: comment)
        case .contentDelivery: LocalizedStringResource("Content delivery", comment: comment)
        case .unrecognized:
            LocalizedStringResource("Unrecognized", comment: "In place of a kind of service: Sight has no entry.")
        }
    }
}
