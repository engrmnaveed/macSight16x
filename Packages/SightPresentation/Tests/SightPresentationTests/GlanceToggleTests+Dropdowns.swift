// SPDX-License-Identifier: Apache-2.0

@testable import SightPresentation
import SightUI
import Testing

/// Where a person goes inside Glance (docs/engineering/views.md §6.11): a tile opens its dropdown in the strip's place;
/// Escape goes back from a dropdown before it closes Glance; the back button, which answers Command-[, goes back and
/// never closes; "Open System" closes Glance from a dropdown as "Open 16x Sight" does from the strip.
extension GlanceToggleTests {
    /// The events that close Glance whatever it shows.
    static let closing: [Event] = [
        .itemClicked, .lostKey(duringItemClick: false), .menuOpening, .spaceChanged, .screensChanged, .meterHidden,
        .openingApp,
    ]

    /// Where Glance is after a run of events, from closed: whether it is open, and the dropdown asked for.
    private static func place(after events: [Event]) -> (isOpen: Bool, dropdown: DropdownKind?) {
        var toggle = GlanceToggle()
        for event in events {
            _ = toggle.handle(event)
        }
        return (toggle.isOpen, toggle.dropdown)
    }

    @Test(arguments: [(GlanceVitalsTile.Kind.cpu, DropdownKind.cpu), (.memory, .memory)])
    func `a tile opens its dropdown, and Escape goes back before it closes Glance`(
        tile: GlanceVitalsTile.Kind,
        kind: DropdownKind
    ) {
        let events: [Event] = [.itemClicked, .tilePressed(tile), .escape, .escape]
        #expect(Self.changes(events) == [.open, .show(kind), .back, .close])
        #expect(Self.place(after: Array(events.prefix(1))) == (true, nil))
        #expect(Self.place(after: Array(events.prefix(2))) == (true, kind))
        #expect(Self.place(after: Array(events.prefix(3))) == (true, nil))
        #expect(Self.place(after: events) == (false, nil))
    }

    @Test func `the back button goes back to the strip and never closes Glance`() {
        #expect(Self.changes([.itemClicked, .tilePressed(.cpu), .backPressed]) == [.open, .show(.cpu), .back])
        // On the strip there is nowhere to go back to, and with Glance closed nothing to go back in.
        #expect(Self.changes([.itemClicked, .backPressed, .escape]) == [.open, nil, .close])
        #expect(Self.changes([.backPressed]) == [nil])
        // Pressed twice before the strip has come back, it goes back once.
        let twice = Self.changes([.itemClicked, .tilePressed(.memory), .backPressed, .backPressed])
        #expect(twice == [.open, .show(.memory), .back, nil])
    }

    /// The network, battery and disk tiles have no dropdown to open yet (P3), so pressing one, were it a button, does
    /// nothing.
    @Test(arguments: [GlanceVitalsTile.Kind.network, .battery, .disk])
    func `a tile with no dropdown opens nothing`(tile: GlanceVitalsTile.Kind) {
        #expect(Self.changes([.itemClicked, .tilePressed(tile), .escape]) == [.open, nil, .close])
    }

    /// The tiles that are buttons are the tiles that open something, and no other.
    @Test func `the tiles that open a dropdown are the CPU's and the memory's`() {
        #expect(DropdownKind.tiles == [.cpu, .memory])
        for tile in GlanceVitalsTile.Kind.allCases {
            let opens = Self.changes([.itemClicked, .tilePressed(tile)]).last != .some(nil)
            #expect(opens == DropdownKind.tiles.contains(tile), "\(tile)")
        }
    }

    @Test func `a tile pressed while Glance is closed opens nothing`() {
        #expect(Self.changes([.tilePressed(.cpu)]) == [nil])
        #expect(Self.changes([.itemClicked, .itemClicked, .tilePressed(.cpu)]) == [.open, .close, nil])
    }

    /// Two presses before the first dropdown has come: the same tile asks once, another tile moves on to its own.
    @Test func `a second press before the swap asks for nothing twice`() {
        #expect(Self.changes([.itemClicked, .tilePressed(.cpu), .tilePressed(.cpu)]) == [.open, .show(.cpu), nil])
        let moved = Self.changes([.itemClicked, .tilePressed(.cpu), .tilePressed(.memory), .escape, .escape])
        #expect(moved == [.open, .show(.cpu), .show(.memory), .back, .close])
    }

    @Test(arguments: closing)
    func `everything that closes Glance closes it from a dropdown too, and it opens on the strip again`(event: Event) {
        let events: [Event] = [.itemClicked, .tilePressed(.cpu), event]
        #expect(Self.changes(events) == [.open, .show(.cpu), .close])
        #expect(Self.place(after: events) == (false, nil))
        // Open again: on the strip, so Escape closes at once.
        #expect(Self.place(after: events + [.itemClicked]) == (true, nil))
        #expect(Self.changes(events + [.itemClicked, .escape]).suffix(2) == [.open, .close])
    }

    @Test func `a click on the item that first takes key from a dropdown closes Glance once`() {
        let changes = Self.changes([
            .itemClicked, .tilePressed(.memory), .lostKey(duringItemClick: true), .itemClicked, .escape,
        ])
        #expect(changes == [.open, .show(.memory), nil, .close, nil])
    }
}
