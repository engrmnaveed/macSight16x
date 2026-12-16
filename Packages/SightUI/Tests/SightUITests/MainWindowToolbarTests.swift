// SPDX-License-Identifier: Apache-2.0

@testable import SightUI
import SwiftUI
import Testing

/// The toolbar's items in each built section (views.md §7.9, §13.5): the depth dial only where the section offers more
/// than one depth (`MainSection.showsDepthDial`), and the range control only in System. A toolbar is drawn only in a
/// window, so this reads the toolbar content the type builds, which holds each item's view as a value.
@MainActor
struct MainWindowToolbarTests {
    /// Whether a value, or anything it holds, is of a type whose name is `name`.
    static func holds(_ value: Any, _ name: String, depth: Int = 0) -> Bool {
        if String(describing: type(of: value)) == name {
            return true
        }
        guard depth < 40 else { return false }
        return Mirror(reflecting: value).children.contains { holds($0.value, name, depth: depth + 1) }
    }

    static func toolbar(in section: MainSection) -> some ToolbarContent {
        let state = MainWindowState(section: section)
        state.select(section)
        return MainWindowToolbar(state: state, subtitle: nil).body
    }

    @Test(arguments: MainSection.built)
    func `the depth dial is in the toolbar where the section offers more than one depth`(section: MainSection) {
        let toolbar = Self.toolbar(in: section)
        #expect(Self.holds(toolbar, "DepthDial") == section.showsDepthDial, "\(section)")
        #expect(Self.holds(toolbar, "SystemRangeControl") == section.hasSystemRange, "\(section)")
        #expect(Self.holds(toolbar, "WindowTitle"), "\(section)")
    }

    /// Activity offers 1× and 4× (views.md §13.9), so its toolbar holds the dial, as System's does.
    @Test func `a depth dial in Activity's toolbar and in System's`() {
        #expect(Self.holds(Self.toolbar(in: .activity), "DepthDial"))
        #expect(Self.holds(Self.toolbar(in: .system), "DepthDial"))
    }

    /// Escape does nothing in Activity at 1× (ruling D14): the window leaves the key alone there.
    @Test func `the Escape key does nothing in Activity`() {
        let state = MainWindowState(section: .activity)
        state.select(.activity)
        #expect(!state.goBackOnEscape())
        #expect(state.section == .activity && state.depth == .glance)
    }
}
