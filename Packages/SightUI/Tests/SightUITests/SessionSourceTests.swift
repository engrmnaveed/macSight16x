// SPDX-License-Identifier: Apache-2.0

import Foundation
import Testing

/// What a session's page must never do, read from its sources (views.md §14.6), beside the rules `AgentsSourceTests`
/// holds for every file of the folder: cut what it shows, promise what is not built, or take a pointer it does not
/// answer. As there, a scan holds the spellings its rules list, one code line at a time, and review holds the rest.
struct SessionSourceTests {
    static let rules: [AgentsSourceTests.Rule] = [
        AgentsSourceTests.Rule(
            name: "nothing is cut: no line limit, no truncation, no shrinking",
            breaks: { line in
                ["lineLimit(", "truncationMode(", "minimumScaleFactor("].contains { line.contains($0) }
            },
            fires: [".lineLimit(1)", ".truncationMode(.tail)", "text.minimumScaleFactor(least)"],
            quiet: [".agentsWrapped()", "let lineLimit = 1", ".fixedSize()"]
        ),
        AgentsSourceTests.Rule(
            name: "no dragging and nothing under the pointer, which are not built",
            breaks: { line in
                ["DragGesture", ".gesture(", "onHover", "onContinuousHover", ".draggable("]
                    .contains { line.contains($0) }
            },
            fires: [".gesture(DragGesture())", ".onHover { isHovered = $0 }", ".onContinuousHover { phase in"],
            quiet: ["Button(action: showAll) {", "let gesture = 1"]
        ),
        AgentsSourceTests.Rule(
            name: "no word of dragging, turning on, pausing or editing",
            breaks: { line in
                ["\"Turn on", "\"Pause", "\"Edit", "drag to", "AgentsText.turnOn", "AgentsText.pause"]
                    .contains { line.contains($0) }
            },
            fires: [
                "localized: \"Turn on\",", "\"9:12 AM to now · drag to select\"", "Text(verbatim: AgentsText.pause)",
            ],
            quiet: ["AgentsText.showAll(count)", "localized: \"Timeline\","]
        ),
    ]

    /// The session's own files in the folder: those named for it.
    static func sources() throws -> [(name: String, text: String)] {
        try AgentsSourceTests.sources().filter { $0.name.hasPrefix("Session") || $0.name.hasPrefix("AgentSession") }
    }

    @Test func `the session's files are read`() throws {
        let names = try Self.sources().map(\.name)
        for name in [
            "AgentSessionPage.swift", "AgentSessionView.swift", "SessionTimelineView.swift",
            "SessionTimelineParts.swift", "SessionLedgerView.swift", "SessionText.swift", "SessionLayout.swift",
            "SessionSamples.swift",
        ] {
            #expect(names.contains(name), "\(name)")
        }
    }

    @Test(arguments: rules.map(\.name))
    func `each rule fires on its fixtures and stays quiet on the others`(name: String) throws {
        let rule = try #require(Self.rules.first { $0.name == name })
        for line in rule.fires {
            #expect(rule.breaks(line), "\(name) must fire on: \(line)")
        }
        for line in rule.quiet {
            #expect(!rule.breaks(line), "\(name) must stay quiet on: \(line)")
        }
    }

    @Test func `no source line breaks a rule`() throws {
        for (name, text) in try Self.sources() {
            for line in AgentsSourceTests.code(text) {
                for rule in Self.rules {
                    #expect(!rule.breaks(line), "\(name): \(rule.name): \(line)")
                }
            }
        }
    }
}
