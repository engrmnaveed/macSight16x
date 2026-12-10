// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightActorsSessions
import SightCore
import Testing

// Rule 3 (decision #60 d): the full path is never shown by default and never logged. Every value a project is made of
// prints as a fixed placeholder, in every way Swift can turn a value into text.

@Suite("The text of a project is never printed")
struct ProjectPrivacyTests {
    static let canary = "canary-Q7Z-private"
    static let path = "/Users/example/dev/\(canary)/acme-api"

    @Test func `no description, reflection or dump of a project value holds a path or a name`() throws {
        let folder = try ProjectFixture.folder(Self.path)
        var session = SessionProject()
        session.observe(ProjectFixture.observed(Self.path), rule: ProjectFixture.rule)
        session.observe(ProjectFixture.observed("/Users/example/dev/\(Self.canary)/other"), rule: ProjectFixture.rule)
        var ledger = ProjectLedger()
        _ = ledger.identifier(for: folder) { ProjectID() }
        let labels = ProjectNaming.labels(for: [folder])
        let label = try #require(labels[folder])

        let values: [(String, Any)] = [
            ("folder", folder), ("finding", ProjectFinding.project(folder)), ("session project", session),
            ("label", label), ("labels", labels), ("ledger", ledger), ("rule", ProjectFixture.rule),
            ("observed directory", ProjectFixture.observed(Self.path)),
        ]
        for (what, value) in values {
            for text in ProjectFixture.representations(of: value) {
                for secret in [Self.canary, "acme-api", "example", "Users"] {
                    #expect(!text.contains(secret), "The text of a \(what) holds a path or a name.")
                }
            }
        }
    }

    @Test func `the label has the name for the screen, and only that`() throws {
        let folder = try ProjectFixture.folder(Self.path)
        let label = try #require(ProjectNaming.labels(for: [folder])[folder])

        #expect(label.name == "acme-api")
        #expect(label.parent == nil)
    }
}
