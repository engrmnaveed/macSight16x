// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightPresentation
import SightUI
import Testing

/// Opening and closing Glance in the order the app does it (docs/engineering/views.md §6.7): each event goes to
/// `GlanceToggle`, which decides at once; an opening then waits in a task of its own, while a closing is done in the
/// same turn. So Glance can be asked to close before its opening has begun. Whatever the order, the per-process sampler
/// is held only while Glance is open, and let go wherever in Glance it closes from.
extension DropdownFeedTests {
    /// What the app's panel does with an event, less the panel (`GlanceController`).
    @MainActor
    private final class Panel {
        private let feed: GlanceFeed
        private var toggle = GlanceToggle()
        private var tasks: [Task<Void, Never>] = []
        /// How many openings ended with something to show.
        private(set) var shown = 0

        init(_ feed: GlanceFeed) {
            self.feed = feed
        }

        /// Whether Glance is meant to be open.
        var isOpen: Bool {
            toggle.isOpen
        }

        func handle(_ event: GlanceToggle.Event) {
            switch toggle.handle(event) {
            case .open:
                tasks.append(Task {
                    if await feed.open(while: { toggle.isOpen }) {
                        shown += 1
                    }
                })
            case .close: feed.close()
            case let .show(kind): tasks.append(Task { await feed.show(kind) })
            case .back: tasks.append(Task { await feed.back() })
            case nil: break
            }
        }

        /// Returns once everything asked for so far has been done.
        func settle() async {
            for task in tasks {
                await task.value
            }
        }
    }

    // MARK: - Closed before the opening began

    /// A double-click on the item while the main thread is busy: both clicks are handled before the opening runs.
    @Test(arguments: GlanceToggleTests.closing)
    func `closed before its opening began, Glance stays closed and holds nothing`(event: GlanceToggle.Event) async {
        let world = await Self.world()
        let panel = Panel(world.feed)
        panel.handle(.itemClicked)
        panel.handle(event)
        await panel.settle()
        await world.board.settle()
        #expect(!panel.isOpen && !world.feed.isOpen)
        #expect(world.holds.asked.isEmpty)
        #expect(world.feed.modelsBuilt == 0 && world.feed.content == nil && panel.shown == 0)
        #expect(await world.provider.attentions.allSatisfy(\.watched.isEmpty))
    }

    @Test func `closed and opened again before the first opening began, Glance opens and is held once`() async {
        let world = await Self.world()
        let panel = Panel(world.feed)
        for _ in 0 ..< 3 {
            panel.handle(.itemClicked)
        }
        await panel.settle()
        #expect(panel.isOpen && world.feed.isOpen && world.feed.content != nil)
        #expect(panel.shown > 0)
        #expect(world.holds.asked == [true])
        panel.handle(.itemClicked)
        #expect(world.holds.asked == [true, false])
    }

    /// Closed once the opening has begun, and before its first model has come: there is nothing to show.
    @Test func `closed while its first model is being built, Glance shows nothing and holds nothing`() async {
        let world = await Self.world()
        let panel = Panel(world.feed)
        await world.provider.hold()
        panel.handle(.itemClicked)
        await world.provider.waitUntilHeld()
        #expect(world.feed.isOpen)
        panel.handle(.itemClicked)
        await world.provider.release()
        await panel.settle()
        #expect(!world.feed.isOpen && world.feed.content == nil && panel.shown == 0)
        #expect(world.holds.asked == [true, false])
    }

    // MARK: - Closed from a dropdown

    /// "Open System" is one way to close Glance from a dropdown, and a click elsewhere another.
    @Test(arguments: DropdownKind.allCases)
    func `closing from a dropdown lets the per-process sampler go`(kind: DropdownKind) async {
        let world = await Self.world()
        await world.feed.open()
        await world.feed.show(kind)
        #expect(world.feed.route == .dropdown(kind))
        #expect(world.holds.asked == [true])
        world.feed.close()
        #expect(world.holds.asked == [true, false])
    }

    @Test(arguments: DropdownKind.allCases)
    func `closing while a dropdown is being built lets the per-process sampler go`(kind: DropdownKind) async {
        let world = await Self.world()
        await world.feed.open()
        await world.provider.hold()
        let showing = Task { await world.feed.show(kind) }
        await world.provider.waitUntilHeld()
        world.feed.close()
        await world.provider.release()
        await showing.value
        #expect(!world.feed.isOpen && world.feed.content == nil)
        #expect(world.holds.asked == [true, false])
    }

    /// The tile is pressed and Glance closed in one turn, before the dropdown was asked for.
    @Test func `a tile pressed as Glance closes neither opens it again nor holds anything`() async {
        let world = await Self.world()
        let panel = Panel(world.feed)
        panel.handle(.itemClicked)
        await panel.settle()
        panel.handle(.tilePressed(.cpu))
        panel.handle(.openingApp)
        await panel.settle()
        await world.board.settle()
        #expect(!world.feed.isOpen && world.feed.content == nil)
        #expect(world.holds.asked == [true, false])
        #expect(await world.processes.watched.last != true)
    }
}
