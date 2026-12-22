// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightPresentation
import SightUI
import Testing

/// What Glance's panel draws (`GlanceFeed.content`; docs/engineering/views.md §6.11): the model of the route shown,
/// through every way of going from one to the other, so the panel is never empty while Glance is open.
extension DropdownFeedTests {
    /// The route `content` says is shown.
    private static func shown(_ feed: GlanceFeed) -> GlanceFeed.Route? {
        switch feed.content {
        case .strip: .strip
        case .dropdown(.cpu): .dropdown(.cpu)
        case .dropdown(.memory): .dropdown(.memory)
        case .dropdown(.network): .dropdown(.network)
        case .dropdown(.disk): .dropdown(.disk)
        case .dropdown(.battery): .dropdown(.battery)
        case nil: nil
        }
    }

    @Test func `the content is the strip's, then the dropdown's, then the strip's again`() async throws {
        let world = await Self.world()
        #expect(world.feed.content == nil)
        await world.feed.open()
        #expect(try world.feed.content == .strip(#require(world.feed.model)))
        for kind in DropdownKind.allCases {
            await world.feed.show(kind)
            #expect(Self.shown(world.feed) == .dropdown(kind))
            #expect(try world.feed.content == .dropdown(#require(world.feed.dropdown)))
            await world.feed.back()
            #expect(try world.feed.content == .strip(#require(world.feed.model)))
        }
        world.feed.close()
        #expect(world.feed.content == nil)
    }

    /// While a route's first model is built the route left is still there to draw, whichever way Glance goes.
    @Test func `the content is there while the next route is built`() async {
        let world = await Self.world()
        await world.feed.open()
        await world.provider.hold()
        let showing = Task { await world.feed.show(.cpu) }
        await world.provider.waitUntilHeld()
        #expect(Self.shown(world.feed) == .strip)
        await world.provider.release()
        await showing.value
        #expect(Self.shown(world.feed) == .dropdown(.cpu))
        await world.provider.hold()
        let going = Task { await world.feed.back() }
        await world.provider.waitUntilHeld()
        #expect(Self.shown(world.feed) == .dropdown(.cpu))
        await world.provider.release()
        await going.value
        #expect(Self.shown(world.feed) == .strip)
    }

    /// The app's order: `GlanceToggle` decides on each press at once, and its changes go to the feed one after the
    /// other. Whatever is pressed while a first model is being built, the feed ends where the toggle says it is.
    @Test func `pressing faster than the feed builds ends where the toggle says`() async {
        let runs: [[GlanceToggle.Event]] = [
            [.tilePressed(.cpu), .escape],
            [.tilePressed(.cpu), .backPressed, .tilePressed(.memory)],
            [.tilePressed(.memory), .escape, .tilePressed(.memory)],
            [.tilePressed(.cpu), .tilePressed(.memory), .backPressed, .backPressed],
            [.tilePressed(.network), .backPressed, .tilePressed(.disk)],
            [.tilePressed(.battery), .escape, .tilePressed(.network)],
        ]
        for events in runs {
            let world = await Self.world()
            var toggle = GlanceToggle()
            _ = toggle.handle(.itemClicked)
            await world.feed.open()
            await world.provider.hold()
            var tasks: [Task<Void, Never>] = []
            for event in events {
                switch toggle.handle(event) {
                case let .show(kind): tasks.append(Task { await world.feed.show(kind) })
                case .back: tasks.append(Task { await world.feed.back() })
                case .open, .close: Issue.record("\(event) opened or closed Glance")
                case nil: break
                }
            }
            await world.provider.waitUntilHeld()
            await world.provider.release()
            for task in tasks {
                await task.value
            }
            #expect(Self.shown(world.feed) == toggle.dropdown.map(GlanceFeed.Route.dropdown) ?? .strip, "\(events)")
        }
    }
}
