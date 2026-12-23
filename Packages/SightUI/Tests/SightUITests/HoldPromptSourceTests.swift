// SPDX-License-Identifier: Apache-2.0

import Foundation
import Testing

/// What the hold prompt's sources must never do, read from them (views.md §12.13). The rules of the other folders
/// (`NetworkSourceTests`): search a name's text, read it as a localized key or as Markdown, or set a color or a size
/// that is not a token's or `HoldLayout`'s. And its own: answer a key, take the keyboard, look like an alert of the
/// system's, or move by an animation.
///
/// `HoldPromptAccessibilityTests` presses keys on the view as drawn. This one also holds the states it does not draw.
struct HoldPromptSourceTests {
    /// The Holds folder of `SightUI`'s sources.
    static let folder = NetworkSourceTests.folder.deletingLastPathComponent().appending(path: "Holds")

    /// The sources that draw or set a size, where a literal size or color would be a defect.
    static let drawing = [
        "HoldChoiceButton.swift", "HoldDetails.swift", "HoldLayout.swift", "HoldNoticeView.swift",
        "HoldPromptParts.swift", "HoldPromptView.swift",
    ]

    /// The one source that makes fixed words.
    static let words = "HoldPromptText.swift"

    /// Every other source, which draws nothing.
    static let values = [
        "HoldPreviews.swift", "HoldPromptActions.swift", "HoldPromptContent.swift", "HoldPromptDetails.swift",
        "HoldPromptForms.swift", "HoldPromptSpoken.swift", "HoldPromptState.swift", "HoldSamples+Answers.swift",
        "HoldSamples+Long.swift", "HoldSamples+States.swift", "HoldSamples.swift",
    ]

    /// What would let a key answer: a shortcut, a default or a cancel button, or a key read by hand.
    static let keys = [
        ".keyboardShortcut", ".defaultAction", ".cancelAction", "onKeyPress", "keyDown", "performKeyEquivalent",
        "cancelOperation", ".onExitCommand", ".onCommand", ".onSubmit",
    ]

    /// What would take the keyboard from the program the person types in.
    static let focus = [
        "@FocusState", ".focused(", "defaultFocus", "prefersDefaultFocus", "focusedValue", "makeFirstResponder",
        "becomeFirstResponder", "AccessibilityFocusState", "accessibilityFocused(",
    ]

    /// What would look like the system asking, or give an answer a look of its own in place of the tokens'.
    static let system = [
        ".bordered", ".borderedProminent", ".glass", ".alert(", ".confirmationDialog(", "NSAlert", "role: .destructive",
        "role: .cancel", ".accentColor", ".controlSize(",
    ]

    /// What would move a part while it is on screen, or change one by a clock of the view's own.
    static let motion = [
        "withAnimation", ".animation(", ".transition(", "matchedGeometryEffect", "TimelineView", "Timer", ".task",
        "Date.now", ".onAppear",
    ]

    static func sources() throws -> [(name: String, text: String)] {
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path()).filter { $0.hasSuffix(".swift") }
        return try names.sorted().map { try ($0, String(contentsOf: folder.appending(path: $0), encoding: .utf8)) }
    }

    /// Every rule that fires on a line of a source.
    static func violations(_ line: String, file: String) -> [String] {
        var found = (NetworkSourceTests.searching + keys + focus + system + motion).filter { line.contains($0) }
        if line.contains("Text(\"") {
            found.append("a Text from a literal")
        }
        found += NetworkSourceTests.localization(line, file: file == words ? NetworkSourceTests.words : file)
        if drawing.contains(file) {
            found += NetworkSourceTests.sizes(line) + NetworkSourceTests.colors(line)
        }
        return found
    }

    /// A source added to the folder is listed as one that draws or one that does not, so none escapes the rules.
    @Test func `every source of the folder is listed`() throws {
        #expect(try Self.sources().map(\.name) == (Self.drawing + Self.values + [Self.words]).sorted())
    }

    @Test func `no source breaks a rule of the scan`() throws {
        for (name, text) in try Self.sources() {
            for line in NetworkSourceTests.code(text) {
                #expect(Self.violations(line, file: name).isEmpty, "\(name): \(line)")
            }
        }
    }

    /// One line for each kind of rule, so that a rule that stops reaching this folder fails here.
    @Test func `the rules fire on lines that break them and leave the others alone`() {
        let breaking: [(file: String, line: String)] = [
            ("HoldPromptView.swift", ".padding(.bottom, 14)"),
            ("HoldChoiceButton.swift", ".background(.tint)"),
            ("HoldPromptParts.swift", "Text(\"\\(who.name)\")"),
            ("HoldPromptSpoken.swift", "let shown = host.range(of: domain)"),
            ("HoldPromptContent.swift", "let word = String(localized: \"Held\")"),
            (Self.words, "localized: name,"),
            ("HoldChoiceButton.swift", ".keyboardShortcut(.defaultAction)"),
            ("HoldPromptView.swift", ".onKeyPress(.escape) { .handled }"),
            ("HoldPromptView.swift", "@FocusState private var answer: Bool"),
            ("HoldChoiceButton.swift", ".buttonStyle(.borderedProminent)"),
            ("HoldPromptView.swift", ".animation(.default, value: state)"),
        ]
        for item in breaking {
            #expect(!Self.violations(item.line, file: item.file).isEmpty, "\(item.file): \(item.line)")
        }
        let fine: [(file: String, line: String)] = [
            ("HoldPromptView.swift", ".padding(.bottom, HoldLayout.choicesBottom)"),
            ("HoldLayout.swift", "static let width: CGFloat = 440"),
            ("HoldChoiceButton.swift", ".contentShape([.interaction, .focusEffect], shape)"),
            ("HoldPromptParts.swift", "Text(verbatim: label)"),
            ("HoldPromptView.swift", ".buttonStyle(.sightQuiet)"),
            (Self.words, "localized: \"Where\","),
        ]
        for item in fine {
            #expect(Self.violations(item.line, file: item.file).isEmpty, "\(item.file): \(item.line)")
        }
    }
}
