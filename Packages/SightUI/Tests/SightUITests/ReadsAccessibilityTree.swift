// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import SwiftUI
import Testing

/// For a test that reads an `AccessibilityTree`: it runs only where the tree of a view whose tree is known comes out as
/// it is known. Elsewhere it fails with one sentence, that it cannot tell, and says nothing of the product
/// (views.md §5.4).
///
/// What SwiftUI gives a window that is never shown is the macOS release's to decide. Without this a release that gives
/// nothing, or gives it in another form, would read as a prompt whose answers VoiceOver cannot find.
struct ReadsAccessibilityTree: TestTrait, SuiteTrait, TestScoping {
    let isRecursive = true

    func provideScope(
        for _: Test, testCase _: Test.Case?, performing function: @Sendable () async throws -> Void
    ) async throws {
        let fault = await Self.fault, release = ReferenceImages.release
        try #require(fault == nil, "cannot tell: on macOS \(release) a known view's tree came out as \(fault ?? "")")
        try await function()
    }

    /// What came out of the known view, where it is not what is known: a group with a heading, a text with a value, and
    /// a button of a known size that can be pressed. Asked once in the process.
    @MainActor static let fault: String? = {
        let presses = Presses()
        let tree = AccessibilityTree(VStack {
            Text(verbatim: "Title").accessibilityAddTraits(.isHeader)
            Text(verbatim: "Drawn")
                .accessibilityElement(children: .ignore)
                .accessibilityAddTraits(.isStaticText)
                .accessibilityLabel(Text(verbatim: "Where"))
                .accessibilityValue(Text(verbatim: "There"))
            Button { presses.count += 1 } label: {
                Text(verbatim: "Press").frame(width: 100, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(verbatim: "Panel")))
        let words = tree.elements.map(\.words), button = tree.button("Press"), size = button?.frame.size ?? .zero
        let known = ["AXGroup | Panel", "AXHeading | Title", "AXStaticText | Where | There", "AXButton | Press"]
        let isPressed = button?.press() == true && presses.count == 1
        return words == known && size == CGSize(width: 100, height: 44) && isPressed
            ? nil : "\(words), the button \(size), pressed: \(isPressed)"
    }()

    @MainActor private final class Presses {
        var count = 0
    }
}

extension Trait where Self == ReadsAccessibilityTree {
    /// The test reads an accessibility tree, and stops where SwiftUI does not give the one it is known to give.
    static var readsAccessibilityTree: Self {
        ReadsAccessibilityTree()
    }
}
