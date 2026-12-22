// SPDX-License-Identifier: Apache-2.0

import SightNet

/// The categories that lower the score (policy-engine §4).
public enum LoweringCategory: String, Sendable, Codable, Hashable, CaseIterable {
    /// A model provider.
    case modelProvider
    /// Code hosting.
    case codeHosting
    /// A package registry.
    case packageRegistry

    /// The lowering category that a category of the knowledge base is, or `nil` for one that does not lower the score.
    init?(_ category: DestinationCategory) {
        switch category {
        case .modelProviders: self = .modelProvider
        case .codeHosting: self = .codeHosting
        case .packageRegistries: self = .packageRegistry
        case .documentation, .messaging, .analytics, .contentDelivery: return nil
        }
    }

    /// The lowering category with this key in a table, or `nil` for any other key.
    init?(key: some Sequence<UInt8>) {
        let category = DestinationCategory.allCases.first { key.elementsEqual($0.rawValue.utf8) }
        guard let category else { return nil }
        self.init(category)
    }
}
