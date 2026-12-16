// SPDX-License-Identifier: Apache-2.0

import SightNet

/// Names a category of the destination knowledge base, such as `code-hosting`. A scope entry for a category means
/// every service the knowledge base places in it; the compiler expands it (policy-engine §3).
public struct CategoryKey: Sendable, Hashable, Codable {
    /// The key: 1 to 64 bytes of `a` to `z`, `0` to `9` and `-`.
    public let rawValue: String

    /// Reads a key, refusing any text that is not one.
    public init(_ text: String) throws(ModelRefusal) {
        guard PolicyText.isKey(text) else { throw .keyNotAllowed }
        rawValue = text
    }

    private init(known text: String) {
        rawValue = text
    }

    /// The key of a category of the knowledge base. Its raw values are the keys a scope names a category by, and all
    /// are of the form, so it cannot fail.
    public init(_ category: DestinationCategory) {
        self.init(known: category.rawValue)
    }

    /// Services that run AI models.
    public static let modelProviders = CategoryKey(.modelProviders)

    /// Code hosting, such as a Git host.
    public static let codeHosting = CategoryKey(.codeHosting)

    /// Package registries.
    public static let packageRegistries = CategoryKey(.packageRegistries)

    /// Documentation sites (the ninth category, added by the lead's ruling L9).
    public static let documentation = CategoryKey(.documentation)

    /// Messaging and mail.
    public static let messaging = CategoryKey(.messaging)

    /// Analytics and telemetry.
    public static let analytics = CategoryKey(.analytics)

    /// Content delivery: pictures, video and page files.
    public static let contentDelivery = CategoryKey(.contentDelivery)

    /// The categories the knowledge base's schema 1 has, in the copy guide's order. A key is open, so this is not every
    /// key a scope may name (`file-drop` is one a policy may name that no file lists yet); it is the ones a knowledge
    /// base file can place a service in.
    public static let known: [CategoryKey] = DestinationCategory.allCases.map(CategoryKey.init)

    /// Compares the keys byte for byte.
    public static func == (lhs: CategoryKey, rhs: CategoryKey) -> Bool {
        PolicyText.same(lhs.rawValue, rhs.rawValue)
    }

    /// Hashes the key's bytes.
    public func hash(into hasher: inout Hasher) {
        PolicyText.hash(rawValue, into: &hasher)
    }

    /// Decodes a key from its text, refusing text that is not one.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        try self.init(container.decode(String.self))
    }

    /// Encodes the key as its text.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}
