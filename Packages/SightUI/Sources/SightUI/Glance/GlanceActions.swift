// SPDX-License-Identifier: Apache-2.0

/// What Glance's controls do (docs/engineering/views.md §6.11). The views only report a press; the app decides.
public struct GlanceActions {
    let tiles: Set<GlanceVitalsTile.Kind>
    let onSelectTile: @MainActor (GlanceVitalsTile.Kind) -> Void
    let onBack: @MainActor () -> Void
    private let onToggle: (@MainActor (GlanceDisclosure) -> Void)?
    private let onOpenWindow: (@MainActor (WindowEntry) -> Void)?
    let onOpenUpdate: (@MainActor () -> Void)?

    /// Makes the actions.
    ///
    /// - Parameters:
    ///   - tiles: The tiles that open a dropdown; the others are not buttons.
    ///   - onSelectTile: A tile was pressed.
    ///   - onBack: A dropdown's back button was pressed, or Command-[.
    ///   - onToggle: The button of an agent's row, or of the line for what else is online, was pressed: the part opens
    ///     in place, or closes if it is open (`GlanceActorList.open`). Without it none has such a button.
    ///   - onOpenWindow: "Open 16x Sight", "Open System" or a line for the rest was pressed, with where it leads.
    ///     Without it there is no footer, on the strip or in a dropdown, and those lines are no buttons.
    ///   - onOpenUpdate: The button of the line for a newer version was pressed. Without it there is no such line.
    public init(
        tiles: Set<GlanceVitalsTile.Kind>,
        onSelectTile: @escaping @MainActor (GlanceVitalsTile.Kind) -> Void,
        onBack: @escaping @MainActor () -> Void,
        onToggle: (@MainActor (GlanceDisclosure) -> Void)? = nil,
        onOpenWindow: (@MainActor (WindowEntry) -> Void)?,
        onOpenUpdate: (@MainActor () -> Void)? = nil
    ) {
        self.tiles = tiles
        self.onSelectTile = onSelectTile
        self.onBack = onBack
        self.onToggle = onToggle
        self.onOpenWindow = onOpenWindow
        self.onOpenUpdate = onOpenUpdate
    }

    /// What the controls under the strip do.
    var actors: GlanceActorActions {
        GlanceActorActions(toggle: onToggle, openAgents: opening(.agents))
    }

    /// What the strip's tiles do: a press remembers the tile, then asks for its dropdown.
    ///
    /// - Parameters:
    ///   - lastTile: The tile whose dropdown was just left, or `nil` as Glance opens.
    ///   - remember: Keeps the tile pressed, so the strip gives it the focus back.
    func tileActions(
        returnsTo lastTile: GlanceVitalsTile.Kind?,
        remember: @escaping @MainActor (GlanceVitalsTile.Kind) -> Void
    ) -> GlanceTileActions {
        GlanceTileActions(kinds: tiles, returnsTo: lastTile) { [onSelectTile] tile in
            remember(tile)
            onSelectTile(tile)
        }
    }

    /// What "Open 16x Sight" does in the strip's footer.
    var openApp: (@MainActor () -> Void)? {
        opening(.app)
    }

    /// What "Open System" does in a dropdown's footer: System, at the page the dropdown's metric belongs to.
    func openSystem(from dropdown: MetricDropdown) -> (@MainActor () -> Void)? {
        opening(dropdown.systemEntry)
    }

    private func opening(_ entry: WindowEntry) -> (@MainActor () -> Void)? {
        guard let onOpenWindow else { return nil }
        return { onOpenWindow(entry) }
    }
}

/// What the controls under Glance's strip do: the agents' rows, the lines for the rest and the line for what else is
/// online. One that is `nil` draws no control.
struct GlanceActorActions {
    /// Opens a part in place, or closes it.
    var toggle: (@MainActor (GlanceDisclosure) -> Void)?

    /// Opens the window at the Agents section.
    var openAgents: (@MainActor () -> Void)?

    /// What pressing a row's button does, or `nil` for a row that does not open.
    func toggle(_ row: GlanceActorRow) -> (@MainActor () -> Void)? {
        guard row.opens != nil, let toggle else { return nil }
        return { toggle(.row(row.id)) }
    }

    /// What pressing the button of the line for what else is online does, or `nil` for a line that names all it counts.
    func toggle(_ online: GlanceOnline) -> (@MainActor () -> Void)? {
        guard !online.programs.isEmpty, let toggle else { return nil }
        return { toggle(.online) }
    }

    /// Which controls there are, for telling whether a region would be drawn the same.
    var controls: [Bool] {
        [toggle != nil, openAgents != nil]
    }
}
