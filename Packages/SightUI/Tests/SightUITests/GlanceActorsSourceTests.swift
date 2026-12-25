// SPDX-License-Identifier: Apache-2.0

import Foundation
import Testing

/// What the sources of the agents in Glance must never do (docs/engineering/views.md §16.2): the rules
/// `AgentsSourceTests` holds for the Agents list, since the same names are drawn here, and those of this screen: only a
/// name is cut, nothing is promised that is not built, and no status color is used. A scan holds the spellings its
/// rules list, one code line at a time, and review holds the rest.
struct GlanceActorsSourceTests {
    /// The files of the agents, of what else is online and of the states in their place.
    static let files = [
        "GlanceActors.swift", "GlanceActorRow.swift", "GlanceActorRowView.swift", "GlanceActorsHeading.swift",
        "GlanceActorsLayout.swift", "GlanceActorsRegion.swift", "GlanceOnline.swift", "GlanceOnlineView.swift",
        "GlancePlaces.swift", "GlancePlacesView.swift", "GlanceSpoken.swift", "GlanceStateViews.swift",
    ]

    /// The previews and their samples: made-up words and sizes for a debug build.
    static let samples = ["GlanceActorsPreviews.swift", "GlanceActorsSamples.swift"]

    static let rules: [AgentsSourceTests.Rule] = [
        AgentsSourceTests.Rule(
            name: "no gesture of its own: a row takes a click through `rowClick`, and nothing is dragged",
            breaks: { line in
                ["DragGesture", ".gesture(", "onHover", "onContinuousHover", ".onTapGesture"]
                    .contains { line.contains($0) }
            },
            fires: [".onHover { isHovered = $0 }", ".onTapGesture(perform: open)"],
            quiet: ["Button(action: press) {", "let gesture = 1", ".rowClick(\"online.row\", press: toggle)"]
        ),
        AgentsSourceTests.Rule(
            name: "no word of turning on, pausing, protecting or reviewing",
            breaks: { line in
                ["Turn on", "turnOn", "Pause", "pauseAgents", "Protection", "Review"].contains { line.contains($0) }
            },
            fires: ["Text(verbatim: GlanceText.turnOn)", "localized: \"Pause\",", "\"Protection is off.\""],
            quiet: ["GlanceText.activeNow", "case .unavailable(sentence):"]
        ),
        AgentsSourceTests.Rule(
            name: "no status color: nothing here is a verdict",
            breaks: { line in
                AgentsSourceTests.matches(line, #"SightColor\.(ok|notice|warn|danger)"#)
            },
            fires: [".foregroundStyle(SightColor.warn)", "SightColor.noticeSoft", "SightColor.ok"],
            quiet: ["SightColor.ink2", "SightColor.surface3", "SightColor.line"]
        ),
        AgentsSourceTests.Rule(
            name: "no animation",
            breaks: { line in
                ["withAnimation", ".animation(", ".transition("].contains { line.contains($0) }
            },
            fires: ["withAnimation { open = true }", ".transition(.opacity)"],
            quiet: ["let animation = 1"]
        ),
        AgentsSourceTests.Rule(
            name: "no state of its own: what is open is in the value",
            breaks: { line in
                AgentsSourceTests.matches(line, #"@(State|StateObject|Binding|AppStorage|SceneStorage)\b"#)
            },
            fires: ["@State private var open = false", "@Binding var open: Bool"],
            quiet: ["@Environment(\\.dropdownBuilds) private var builds"]
        ),
    ]

    static func sources() throws -> [(name: String, text: String)] {
        let folder = GlanceWiringSourceTests.folder.appending(path: "Glance")
        return try files.map { try ($0, String(contentsOf: folder.appending(path: $0), encoding: .utf8)) }
    }

    /// A new file of the agents is added to the list, or this fails.
    @Test func `every file of the agents is read`() throws {
        let folder = GlanceWiringSourceTests.folder.appending(path: "Glance")
        let starts = ["GlanceActor", "GlanceOnline", "GlancePlace", "GlanceSpoken", "GlanceState"]
        let named = try FileManager.default.contentsOfDirectory(atPath: folder.path()).filter { name in
            starts.contains { name.hasPrefix($0) }
        }
        #expect(Set(named) == Set(Self.files + Self.samples))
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
            for line in AgentsSourceTests.code(text) where !Self.looksUpByIdentity(line, in: name) {
                for rule in Self.rules + AgentsSourceTests.rules where !Self.isExempt(name, from: rule) {
                    #expect(!rule.breaks(Self.helped(line)), "\(name): \(rule.name): \(line)")
                }
            }
        }
    }

    /// The one line that looks a row up, by its identity and never by its words.
    private static func looksUpByIdentity(_ line: String, in name: String) -> Bool {
        name == "GlanceActors.swift" && line.contains("kept.contains(where: { $0.id == id")
    }

    /// The sizes that are not tokens stand in the one file made for them.
    private static func isExempt(_ name: String, from rule: AgentsSourceTests.Rule) -> Bool {
        name == "GlanceActorsLayout.swift" && rule.name.hasPrefix("no number as a")
    }

    /// The help tags' words are `GlanceSpoken.help`'s here, where the Agents list has its own.
    private static func helped(_ line: String) -> String {
        line.replacingOccurrences(of: "GlanceSpoken.help(", with: "AgentsSpoken.help(")
    }

    /// Only the two names are held to one line: an agent's with its project, and a program's.
    @Test func `only a name is cut`() throws {
        var cut: [String] = []
        for (name, text) in try Self.sources() {
            let code = AgentsSourceTests.code(text)
            #expect(!code.contains { $0.contains("minimumScaleFactor(") }, "\(name)")
            for line in code where line.contains("lineLimit(") {
                cut.append("\(name): \(line.trimmingCharacters(in: .whitespaces))")
            }
        }
        #expect(cut == ["GlanceActorRowView.swift: .lineLimit(1)", "GlanceOnlineView.swift: .lineLimit(1)"])
    }

    @Test func `every source starts with its license line`() throws {
        for (name, text) in try Self.sources() {
            #expect(text.hasPrefix("// SPDX-License-Identifier: Apache-2.0\n"), "\(name)")
        }
    }
}
