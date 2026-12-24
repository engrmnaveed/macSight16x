// SPDX-License-Identifier: Apache-2.0

@testable import SightUI
import Testing

/// What Glance's controls do and which tiles are controls (docs/engineering/views.md §6.11).
@MainActor
struct GlanceActionsTests {
    /// The strip of a laptop: CPU, memory, network, battery.
    static let tiles = GlanceSamples.firstRun.tiles

    /// What was pressed, in order.
    final class Pressed {
        var tiles: [GlanceVitalsTile.Kind] = []
        var entries: [WindowEntry] = []
    }

    // MARK: Tiles

    /// Only a tile named is a button, and the others stay readouts. The app names every tile that has a dropdown.
    @Test func `only the tiles named are buttons, and each opens its own`() {
        let pressed = Pressed()
        let actions = GlanceTileActions(kinds: [.cpu, .memory]) { pressed.tiles.append($0) }
        #expect(Self.tiles.map(\.kind) == [.cpu, .memory, .network, .battery])
        #expect(Self.tiles.map { actions.action(for: $0.kind) != nil } == [true, true, false, false])
        actions.action(for: .memory)?()
        actions.action(for: .cpu)?()
        actions.action(for: .disk)?()
        #expect(pressed.tiles == [.memory, .cpu])
    }

    /// Pressed in Glance, a tile is remembered, so that it takes the focus back, and then asked for.
    @Test func `a tile pressed in Glance is remembered and asks for its dropdown`() {
        let pressed = Pressed()
        var remembered: [GlanceVitalsTile.Kind] = []
        let actions = GlanceActions(tiles: [.cpu, .memory], onSelectTile: {
            #expect(remembered.last == $0)
            pressed.tiles.append($0)
        }, onBack: {}, onOpenWindow: nil)
        let opening = actions.tileActions(returnsTo: nil) { remembered.append($0) }
        #expect(opening.focused(among: Self.tiles) == .cpu)
        #expect(opening.action(for: .network) == nil)
        opening.action(for: .memory)?()
        #expect(remembered == [.memory] && pressed.tiles == [.memory])
        let returned = actions.tileActions(returnsTo: remembered.last) { remembered.append($0) }
        #expect(returned.focused(among: Self.tiles) == .memory)
        #expect(returned.returnedTo(among: Self.tiles) == .memory)
    }

    /// As Glance opens, the first tile that is a button has the keyboard's focus and VoiceOver is not moved; coming
    /// back from a dropdown, both go to the tile that opened it.
    @Test func `the focus goes to the tile left, or to the first that is a button`() {
        let opening = GlanceTileActions(kinds: [.cpu, .memory]) { _ in }
        #expect(opening.focused(among: Self.tiles) == .cpu)
        #expect(opening.returnedTo(among: Self.tiles) == nil)
        let back = GlanceTileActions(kinds: [.cpu, .memory], returnsTo: .memory) { _ in }
        #expect(back.focused(among: Self.tiles) == .memory)
        #expect(back.returnedTo(among: Self.tiles) == .memory)
        // The strip's own order decides which is first, not the set's.
        let memoryFirst = Array(Self.tiles.reversed())
        #expect(opening.focused(among: memoryFirst) == .memory)
        // No button, no focus.
        #expect(GlanceTileActions(kinds: []) { _ in }.focused(among: Self.tiles) == nil)
    }

    /// The fourth tile can change while its dropdown shows (a battery that comes or goes): the focus falls back.
    @Test func `a tile that is gone or is no button takes no focus`() {
        let gone = GlanceTileActions(kinds: [.cpu, .disk], returnsTo: .disk) { _ in }
        #expect(gone.focused(among: Self.tiles) == .cpu)
        #expect(gone.returnedTo(among: Self.tiles) == nil)
        let readout = GlanceTileActions(kinds: [.cpu], returnsTo: .network) { _ in }
        #expect(readout.focused(among: Self.tiles) == .cpu)
        #expect(readout.returnedTo(among: Self.tiles) == nil)
    }

    // MARK: The footers

    /// "Open 16x Sight" opens the window where it was; "Open System" opens System at the metric's page.
    @Test func `each footer opens the window at its place`() {
        let pressed = Pressed()
        let actions = GlanceActions(tiles: [], onSelectTile: { _ in }, onBack: {}, onOpenWindow: {
            pressed.entries.append($0)
        })
        actions.openApp?()
        actions.openSystem(from: .cpu(DropdownSamples.cpu))?()
        actions.openSystem(from: .memory(DropdownSamples.memory))?()
        actions.openSystem(from: .network(NetworkDropdownSamples.network))?()
        actions.openSystem(from: .disk(DiskDropdownSamples.disk))?()
        actions.openSystem(from: .battery(BatteryDropdownSamples.battery))?()
        let overview = WindowEntry.system(.overview)
        #expect(pressed.entries == [.app, .system(.cpu), overview, overview, overview, overview])
    }

    @Test func `with no window to open there is no footer`() {
        let actions = GlanceActions(tiles: [], onSelectTile: { _ in }, onBack: {}, onOpenWindow: nil)
        #expect(actions.openApp == nil)
        #expect(actions.openSystem(from: .cpu(DropdownSamples.cpu)) == nil)
        #expect(actions.actors.openAgents == nil)
    }

    // MARK: The agents

    /// A row and the line for what else is online each ask for their own part; the lines for the rest open Agents.
    @Test func `each part under the strip asks for itself, and the lines for the rest open Agents`() {
        let pressed = Pressed()
        var toggled: [GlanceDisclosure] = []
        let actions = GlanceActions(
            tiles: [], onSelectTile: { _ in }, onBack: {},
            onToggle: { toggled.append($0) },
            onOpenWindow: { pressed.entries.append($0) }
        ).actors
        actions.toggle(GlanceActorsSamples.claudeCode)?()
        actions.toggle(GlanceActorsSamples.openClaw)?()
        actions.toggle(GlanceActorsSamples.online)?()
        #expect(toggled == [
            .row(GlanceActorsSamples.claudeCode.id), .row(GlanceActorsSamples.openClaw.id), .online,
        ])
        actions.openAgents?()
        #expect(pressed.entries == [.agents])
    }

    /// Nothing that has nothing to open is a button: a row whose maker gave no words for one, a line that names all it
    /// counts, and every part where Glance is given nothing to do with a press.
    @Test func `a part that does not open has no button`() {
        let actions = GlanceActorActions(toggle: { _ in }, openAgents: nil)
        let closed = GlanceActorRow(id: AgentRow.Identity(1), kind: .agent, name: AgentWords(name: "Cursor"))
        #expect(actions.toggle(closed) == nil)
        #expect(actions.toggle(GlanceOnline(line: "macOS is also online.")) == nil)
        let none = GlanceActions(tiles: [], onSelectTile: { _ in }, onBack: {}, onOpenWindow: { _ in }).actors
        #expect(none.toggle(GlanceActorsSamples.claudeCode) == nil && none.toggle(GlanceActorsSamples.online) == nil)
    }
}
