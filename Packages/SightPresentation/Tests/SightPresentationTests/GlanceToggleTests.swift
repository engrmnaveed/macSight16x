// SPDX-License-Identifier: Apache-2.0

@testable import SightPresentation
import Testing

/// When Glance opens and closes (docs/engineering/views.md §6.4): a plain click on the item opens it and a second
/// one closes it; Escape, a click elsewhere, the item's menu, a change of Space or of screens, and the meter going
/// out of sight close it. The panel's own AppKit code only reports these events; this is where they are decided.
@Suite(.hangCeiling)
struct GlanceToggleTests {
    typealias Event = GlanceToggle.Event

    /// The changes a run of events makes, from closed.
    static func changes(_ events: [Event]) -> [GlanceToggle.Change?] {
        var toggle = GlanceToggle()
        return events.map { toggle.handle($0) }
    }

    @Test func `a click on the item opens Glance, and a second click closes it`() {
        #expect(Self.changes([.itemClicked, .itemClicked, .itemClicked]) == [.open, .close, .open])
    }

    @Test(arguments: [
        Event.escape, .lostKey(duringItemClick: false), .menuOpening, .spaceChanged, .screensChanged, .meterHidden,
        .openingApp,
    ])
    func `everything but a click on the item closes an open Glance and leaves a closed one closed`(event: Event) {
        #expect(Self.changes([.itemClicked, event]) == [.open, .close])
        #expect(Self.changes([event]) == [nil])
        var toggle = GlanceToggle()
        _ = toggle.handle(.itemClicked)
        _ = toggle.handle(event)
        #expect(!toggle.isOpen)
    }

    /// A click on the item may take key from the panel before the item's own action runs. That click closes Glance;
    /// it must not close it and then open it again.
    @Test func `a click on the item that first takes key from the panel closes Glance once, and it stays closed`() {
        let changes = Self.changes([.itemClicked, .lostKey(duringItemClick: true), .itemClicked])
        #expect(changes == [.open, nil, .close])
    }

    /// The other order: the item's action closes Glance, then the panel, ordered out, loses key.
    @Test func `losing key after the item closed Glance changes nothing`() {
        let changes = Self.changes([.itemClicked, .itemClicked, .lostKey(duringItemClick: true)])
        #expect(changes == [.open, .close, nil])
        #expect(Self.changes([.itemClicked, .itemClicked, .lostKey(duringItemClick: false)]) == [.open, .close, nil])
    }

    @Test func `a second Escape changes nothing`() {
        #expect(Self.changes([.itemClicked, .escape, .escape]) == [.open, .close, nil])
    }

    @Test func `a closed Glance opens again after any way of closing it`() {
        let ways: [Event] = [
            .escape, .lostKey(duringItemClick: false), .menuOpening, .spaceChanged, .screensChanged, .openingApp,
        ]
        for way in ways {
            #expect(Self.changes([.itemClicked, way, .itemClicked]) == [.open, .close, .open], "after \(way)")
        }
    }
}
