// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightNet
import Testing

/// The categories against copy guide §5, the one place their words are written (destinations.md §6.3).
@Suite("Knowledge base categories")
struct DestinationCategoryTests {
    /// The copy guide's word for each category, written here only to hold the two lists to each other: the product
    /// takes its words from the copy guide, never from this table.
    static let guideWords: [DestinationCategory: String] = [
        .modelProviders: "Model providers",
        .codeHosting: "Code hosting",
        .packageRegistries: "Package registries",
        .documentation: "Documentation",
        .messaging: "Messaging",
        .analytics: "Analytics",
        .contentDelivery: "Content delivery",
    ]

    /// The two categories a person sees that no file may state: the person's own label and a host no service names.
    static let notInFiles = ["Your own services", "Unrecognized"]

    /// Copy guide §5's line of destination categories, as its list of words.
    static func guideCategories() throws -> [String] {
        let path = BundledList.repositoryRoot.appending(path: "docs/design/copy-guide.md")
        let text = try String(contentsOf: path, encoding: .utf8)
        let prefix = "**Destination categories** (B9, X5): "
        let line = try #require(text.split(separator: "\n").first { $0.hasPrefix(prefix) }, "no line of categories")
        let list = try #require(line.dropFirst(prefix.count).split(separator: ".").first)
        return list.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
    }

    @Test func `the categories and the two no file may state are the copy guide's list, in its order`() throws {
        let guide = try Self.guideCategories()
        let fromFiles = guide.filter { !Self.notInFiles.contains($0) }

        #expect(guide.count == DestinationCategory.allCases.count + Self.notInFiles.count)
        #expect(Self.notInFiles.allSatisfy(guide.contains))
        #expect(fromFiles == DestinationCategory.allCases.compactMap { Self.guideWords[$0] })
    }

    @Test func `each category's key is its words in lower case, with hyphens for spaces`() {
        for category in DestinationCategory.allCases {
            let words = Self.guideWords[category] ?? ""
            #expect(category.rawValue == words.lowercased().replacingOccurrences(of: " ", with: "-"), "\(category)")
        }
    }

    @Test func `the keys the policy's presets name are among the categories`() {
        // `CategoryKey` in SightPolicy names these three for the Coding agent preset (policy-engine §3).
        for key in ["code-hosting", "package-registries", "documentation"] {
            #expect(DestinationCategory(rawValue: key) != nil, "\(key)")
        }
    }

    @Test func `this Mac only is not a category: it comes from the address alone`() {
        #expect(DestinationCategory.allCases.allSatisfy { !$0.rawValue.contains("mac") })
    }

    @Test(arguments: DestinationCategory.allCases)
    func `a file names each category by its key and is read`(_ category: DestinationCategory) throws {
        let knowledge = try KnowledgeFile.read(KnowledgeFile.with(KnowledgeFile.service(
            category: .string(category.rawValue)
        )))

        #expect(knowledge.services.first?.category == category)
    }
}
