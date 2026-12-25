// SPDX-License-Identifier: Apache-2.0

import Foundation
import Testing

/// No control of `SightUI` loses its accessibility element (views.md §3): one whose element is replaced, merged or
/// hidden after it is made has no role and no press, so VoiceOver reads it and cannot use it. The whole package is read
/// (`ControlElementScan`), with fixtures that must be found and fixtures that must not.
struct ControlElementTests {
    /// Every Swift source of `SightUI`, by its path in the package.
    static func sources() throws -> [(name: String, text: String)] {
        let folder = URL(filePath: #filePath)
            .deletingLastPathComponent() // SightUITests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // SightUI
            .appending(path: "Sources/SightUI")
        let paths = try FileManager.default.subpathsOfDirectory(atPath: folder.path())
        return try paths.filter { $0.hasSuffix(".swift") }.sorted().map {
            try ($0, String(contentsOf: folder.appending(path: $0), encoding: .utf8))
        }
    }

    @Test func `no control of the package has its element replaced or hidden`() throws {
        let sources = try Self.sources()
        let read = ["Activity", "Agents", "Connections", "Dropdowns", "Glance", "Network", "Now", "System", "Window"]
        for folder in read {
            #expect(sources.contains { $0.name.hasPrefix("\(folder)/") }, "\(folder) is read")
        }
        let findings = ControlElementScan(sources).findings()
        let hidden = findings.map { "\($0.file): \($0.control) under \($0.modifier)" }
        #expect(hidden == Self.hiddenOnPurpose, "\(findings)")
    }

    /// What is hidden on purpose: each place by its name, with the modifier that hides it.
    ///
    /// One control. A button has one key, so the button that gives Return to a question's Cancel is a second one, which
    /// nobody sees and VoiceOver must not read (views.md §20.7). The one it stands behind does the same and keeps its
    /// element: `SettingsQuestionTests` holds that one Cancel is read, and can be pressed.
    ///
    /// And one that is only laid out: the hold prompt's step for the scope, whose buttons do nothing there, keeps the
    /// room that the step takes when it opens (§12.13). `HoldPromptAccessibilityTests` holds what can be pressed.
    static let hiddenOnPurpose = [
        "Holds/HoldPromptView.swift: HoldScope under .hidden",
        "Settings/SettingsQuestionView.swift: Button under .opacity",
        "Settings/SettingsQuestionView.swift: Button under .accessibilityHidden",
    ]

    /// Code in which a control loses its element, with the control named.
    static let found: [(control: String, code: String)] = [
        ("Button", """
        Button(action: toggle) { row }
            .buttonStyle(.plain)
            .onHover { isHovered = $0 }
            .accessibilityElement(children: .ignore)
            .spoken(words)
        """),
        ("Button", """
        Button(action: toggle) {
            HStack { Text(verbatim: "}") } // a brace } in a comment
        }
        .buttonStyle(.plain)
        .frame(width: 20)
        .padding(4)
        .frameProbe("group.\\(names["a"] ?? "}")")
        .accessibilityElement(children: .ignore)
        """),
        ("Button", "return Button { press() } label: { glyph }\n    .accessibilityElement()"),
        ("Button", "VStack { words; Button(title, action: press) }.accessibilityElement(children: .combine)"),
        ("Toggle", "Toggle(isOn: $isOn) { label }.accessibilityHidden(true)"),
        ("Toggle", "Toggle(isOn: $isOn) { label }.accessibilityHidden(isHidden)"),
        ("Link", "Link(destination: page) { label }.accessibilityRepresentation { Text(verbatim: title) }"),
        ("Button", "Button(action: press) { label }.accessibilityRemoveTraits(.isButton)"),
        ("Button", "Button(action: pause) { label }.agentsCell(opens: true)"),
        ("Button", "Button(action: press) { label }\n    .hidden()"),
        ("Button", "Button(action: press) { label }.buttonStyle(.plain).opacity(0)"),
        ("Button", "HStack { Button(title, action: press) }.opacity(0.0)"),
        ("Button", "Button(action: press) { label }.opacity(isHovered ? 1 : 0)"),
        ("Button", "Button(action: press) { label }.opacity(.zero)"),
        ("closeButton", """
        struct Bar: View {
            var body: some View { HStack { closeButton }.accessibilityElement(children: .ignore) }
            private var closeButton: some View { Button(action: close) { glyph } }
        }
        """),
        ("Bar", """
        struct Bar: View { var body: some View { Inner() } }
        struct Inner: View { var body: some View { Button(action: close) { glyph } } }
        struct Page: View { var body: some View { Bar().accessibilityHidden(true) } }
        """),
    ]

    /// Code in which each control keeps its element.
    static let kept = [
        "Button(action: toggle) { row }\n    .buttonStyle(.plain)\n    .spoken(words)\n    .accessibilityAddTraits(.x)",
        "Button(action: toggle) { Image(systemName: symbol).accessibilityHidden(true) }.accessibilityLabel(title)",
        "HStack { words; Button(title, action: press) }.accessibilityElement(children: .contain)",
        "HStack {\n    words.accessibilityElement(children: .ignore)\n    Button(title, action: press)\n}",
        "if let press {\n    Button(action: press) { row }\n} else {\n    row.accessibilityHidden(true)\n}",
        "Button(action: press) { row }.accessibilityHidden(false)",
        "// Button(action: press) { row }.accessibilityElement(children: .ignore)",
        "row.contentShape(Rectangle()).onTapGesture(perform: press).accessibilityElement(children: .ignore)",
        "Text(verbatim: \"Button {\").accessibilityElement(children: .ignore)",
        "Button(action: press) { glyph.hidden() }.opacity(isOn ? 1 : 0.45)",
        "Button(action: press) { glyph.opacity(0) }.opacity(1.0)",
        "List { Button(title, action: press) }.scrollIndicators(.hidden)",
        // A label, a member and a view's own static function that share a name with what holds a button.
        """
        struct Bar: View {
            var body: some View { field(one).accessibilityElement(children: .contain) }
            func field(_ field: Field) -> some View { HStack { title(field).accessibilityHidden(true); button } }
            func title(_ field: Field) -> some View { Text(verbatim: field.button) }
            var button: some View { Button(action: close) { glyph(Bar.symbol).accessibilityHidden(true) } }
        }
        """,
    ]

    @Test(arguments: found)
    func `a control that loses its element is found`(control: String, code: String) {
        let findings = ControlElementScan([("Fixture.swift", code)]).findings()
        #expect(findings.map(\.control) == [control], "\(code)")
    }

    @Test(arguments: kept)
    func `a control that keeps its element is not`(code: String) {
        #expect(ControlElementScan([("Fixture.swift", code)]).findings() == [], "\(code)")
    }

    @Test func `a finding says where it is`() {
        let code = "let one = 1\nButton(action: press) { row }\n    .accessibilityElement(children: .ignore)\n"
        let findings = ControlElementScan([("Row.swift", code)]).findings()
        #expect(findings.map(\.description) == ["Row.swift:3: Button under .accessibilityElement"])
    }
}
