// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// The buttons VoiceOver can press in the value a view's body makes, each by its own action.
///
/// SwiftUI builds no accessibility tree without an assistive client, so a test cannot ask the tree. It can read the
/// view's value: a button under a modifier that puts another element in its place (`.accessibilityElement(children:)`
/// with `.ignore` or `.combine`, a representation) has lost its role and its press, and is not counted here. A label, a
/// value, a hint and a trait leave the button's element as it is. That a button is hidden is not read from the value:
/// the scan of the sources holds it (`ControlElementTests`).
///
/// This rests on SwiftUI's own type names, which a later release may change. The tests that use it then find no button
/// where there is one and fail; they are to be written anew, not removed.
@MainActor
enum PressableButtons {
    static func actions(in value: Any, depth: Int = 0) -> [@MainActor () -> Void] {
        guard depth < 60, !isReplaced(value) else { return [] }
        let parts = Mirror(reflecting: value).children
        if String(reflecting: type(of: value)).hasPrefix("SwiftUI.Button<") {
            let action = parts.first { $0.label == "action" }.map { Mirror(reflecting: $0.value).children }
            return action?.compactMap { closure($0.value) } ?? []
        }
        return parts.flatMap { actions(in: $0.value, depth: depth + 1) }
    }

    /// A button's action as a closure a test can call. SwiftUI keeps it as `@MainActor () -> Void`, which this
    /// language mode reads as `@Sendable` too, so a cast with `as?` refuses it.
    private static func closure(_ value: Any) -> (@MainActor () -> Void)? {
        func cast<Action>(_ action: Action) -> (@MainActor () -> Void)? {
            // Safe: the two types differ only in `@Sendable`, which has no part in how a closure is kept or called,
            // and it is called here on the main actor alone.
            String(reflecting: Action.self) == "@Swift.MainActor () -> ()"
                ? unsafeBitCast(action, to: (@MainActor () -> Void).self) : action as? @MainActor () -> Void
        }
        return cast(value)
    }

    /// Whether a value is a view whose accessibility element is another in its place.
    private static func isReplaced(_ value: Any) -> Bool {
        guard String(reflecting: type(of: value)).hasPrefix("SwiftUI.ModifiedContent<"),
              let modifier = Mirror(reflecting: value).children.first(where: { $0.label == "modifier" })?.value
        else { return false }
        let name = String(reflecting: type(of: modifier))
        if name.hasSuffix("AccessibilityContainerModifier") {
            return !holds("AccessibilityChildBehavior.Contain", modifier)
        }
        return name.contains("AccessibilityRepresentationModifier")
    }

    /// Whether a value, or one inside it, is of the type with this name.
    private static func holds(_ name: String, _ value: Any, depth: Int = 0) -> Bool {
        guard depth < 10 else { return false }
        return String(reflecting: type(of: value)).hasSuffix(name)
            || Mirror(reflecting: value).children.contains { holds(name, $0.value, depth: depth + 1) }
    }
}
