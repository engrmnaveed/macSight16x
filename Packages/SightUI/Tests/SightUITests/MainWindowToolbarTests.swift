// SPDX-License-Identifier: Apache-2.0

@testable import SightUI
import SwiftUI
import Testing

/// The toolbar's items in each built section on the sample day (views.md §7.9, §13.5): the depth dial only where the
/// section offers more than one depth (`MainWindowState.showsDepthDial`), and the range control only in System. A
/// toolbar is drawn only in a window, so this reads the toolbar content the type builds, which holds each item's view
/// as a value. A live day's toolbar is in `LiveDayDepthTests`.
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
        #expect(Self.holds(toolbar, "DepthDial") == MainWindowState(section: section).showsDepthDial, "\(section)")
        #expect(Self.holds(toolbar, "SystemRangeControl") == section.hasSystemRange, "\(section)")
        #expect(Self.holds(toolbar, "WindowTitle"), "\(section)")
    }

    /// Activity offers 1× and 4× (views.md §13.10), so its toolbar holds the dial, as System's does. Now (§16.6),
    /// Agents (§14.7) and Network (§15.6) offer 1× alone, so their toolbars hold none: a control with one choice is not
    /// a control.
    @Test func `a depth dial in Activity's toolbar and in System's, and none in Now's, Agents' and Network's`() {
        #expect(Self.holds(Self.toolbar(in: .activity), "DepthDial"))
        #expect(Self.holds(Self.toolbar(in: .system), "DepthDial"))
        #expect(!Self.holds(Self.toolbar(in: .now), "DepthDial"))
        #expect(!Self.holds(Self.toolbar(in: .agents), "DepthDial"))
        #expect(!Self.holds(Self.toolbar(in: .network), "DepthDial"))
    }

    /// The first value of a type that a value holds, found as `holds` finds it.
    static func first<Found>(_ type: Found.Type, in value: Any, depth: Int = 0) -> Found? {
        if let found = value as? Found {
            return found
        }
        guard depth < 40 else { return nil }
        for child in Mirror(reflecting: value).children {
            if let found = first(type, in: child.value, depth: depth + 1) {
                return found
            }
        }
        return nil
    }

    /// How far, at 2×, a label's most inked pixel stands from the well behind it, summed over the color channels.
    static func ink(_ pixels: Pixels, _ rect: CGRect, scheme: ColorScheme) -> Int {
        let background = rgba(.surface2, scheme)
        let inked = mostInked(pixels, in: rect, background: background)
        let pixel = pixels[inked.column, inked.row] ?? background
        return zip(pixel.prefix(3), background).map { abs($0 - $1) }.reduce(0, +)
    }

    /// The dial the toolbar holds in Activity draws its 16× segment disabled, at the faded segment's opacity, where
    /// System's draws every segment whole (the review's U05: the dial's own enabled state, drawn).
    @Test(arguments: [ColorScheme.light, .dark])
    func `the dial in Activity draws 16× disabled, and System's does not`(scheme: ColorScheme) throws {
        for (section, faded) in [(MainSection.activity, true), (.system, false)] {
            let dial = try #require(Self.first(DepthDial.self, in: Self.toolbar(in: section)), "\(section)")
            let pixels = try WindowCheck.pixels(of: dial, scheme: scheme)
            let rects = WindowCheck.rects(of: dial, scheme: scheme)
            // 4× and 16× are both unchosen (the section is at 1×), so both labels are `ink-2`, the one faded or not.
            let detail = try #require(rects["dial.label.4"])
            let inspect = try #require(rects["dial.label.16"])
            let ratio = Double(Self.ink(pixels, inspect, scheme: scheme)) / Double(Self.ink(
                pixels,
                detail,
                scheme: scheme
            ))
            if faded {
                #expect(abs(ratio - WindowLayout.disabledSegmentOpacity) < 0.1, "\(section): \(ratio)")
            } else {
                #expect(abs(ratio - 1) < 0.1, "\(section): \(ratio)")
            }
        }
        #expect(!DepthDial.isEnabled(.inspect, offered: MainSection.activity.depths))
        #expect(DepthDial.isEnabled(.inspect, offered: MainSection.system.depths))
    }

    /// Escape does nothing in Activity at 1× (ruling D14): the window leaves the key alone there.
    @Test func `the Escape key does nothing in Activity`() {
        let state = MainWindowState(section: .activity)
        state.select(.activity)
        #expect(!state.goBackOnEscape())
        #expect(state.section == .activity && state.depth == .glance)
    }
}
