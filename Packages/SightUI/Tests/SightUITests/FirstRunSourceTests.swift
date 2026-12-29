// SPDX-License-Identifier: Apache-2.0

import Foundation
import Testing

/// What the first run's sources must never do, read from them (views.md §18). The rules of the other folders
/// (`NetworkSourceTests`): set a color or a size that is not a token's or `FirstRunLayout`'s, or read a text as a key.
/// And its own: make a word of its own, look like something of the system's, or move by an animation.
struct FirstRunSourceTests {
    static let folder = NetworkSourceTests.folder.deletingLastPathComponent().appending(path: "FirstRun")

    /// The sources that draw, where a literal size or color would be a defect. The wordmark is a component.
    static let drawing = [
        "FirstRunChoices.swift", "FirstRunParts.swift", "FirstRunView.swift", "../Components/SightWordmark.swift",
    ]

    /// Every other source of the folder. `FirstRunLayout` is where the sizes stand.
    static let values = [
        "FirstRunActions.swift", "FirstRunLayout.swift", "FirstRunPage.swift", "FirstRunPreviews.swift",
        "FirstRunSamples.swift",
    ]

    /// Every sentence is an input, so no source here makes one, not even in a file for words.
    static let words = [
        "localized:", "LocalizationValue(", "LocalizedStringResource(", "NSLocalizedString(", "LocalizedStringKey",
        "Text(\"",
    ]

    /// What would look like the system asking, or open something of its own.
    static let system = [
        ".alert(", ".confirmationDialog(", "NSAlert", ".sheet(", ".popover(", ".borderedProminent", ".glass", "Link(",
        "openURL", "Image(",
    ]

    /// What would move a part while it is on screen.
    static let motion = [
        "withAnimation", ".animation(", ".transition(", "matchedGeometryEffect", "TimelineView", "Timer",
    ]

    static func code(_ name: String) throws -> [String] {
        try NetworkSourceTests.code(String(contentsOf: folder.appending(path: name), encoding: .utf8))
    }

    static func violations(_ line: String) -> [String] {
        (words + system + motion).filter { line.contains($0) }
            + NetworkSourceTests.sizes(line) + NetworkSourceTests.colors(line)
    }

    /// A source added to the folder is listed as one that draws or one that does not, so none escapes the rules.
    @Test func `every source of the folder is listed`() throws {
        let names = try FileManager.default.contentsOfDirectory(atPath: Self.folder.path())
        #expect(names.sorted() == (Self.drawing.filter { !$0.hasPrefix("..") } + Self.values).sorted())
    }

    @Test(arguments: drawing)
    func `no source that draws breaks a rule`(name: String) throws {
        let code = try Self.code(name)
        #expect(!code.isEmpty)
        for line in code {
            #expect(Self.violations(line).isEmpty, "\(name): \(line)")
        }
    }

    @Test(arguments: [
        "Text(\"Start\")", "Button(String(localized: \"Start\")) {}", ".padding(.top, 52)", ".frame(width: 680)",
        ".foregroundStyle(.secondary)", ".alert(title, isPresented: $asks)", "withAnimation { shown += 1 }",
    ])
    func `each rule fires on a line that breaks it`(line: String) {
        #expect(!Self.violations(line).isEmpty)
    }

    /// Without it the next screen's title would be the same view with other words, and would not ask to be read.
    @Test func `another screen is another view`() throws {
        #expect(try Self.code("FirstRunView.swift").contains { $0.contains(".id(page.kind)") })
        #expect(try Self.code("FirstRunParts.swift").contains { $0.contains(".onAppear { titleIsRead = true }") })
    }
}
