// SPDX-License-Identifier: Apache-2.0

/// What Glance's controls do (docs/engineering/views.md §6.11). The views only report a press; the app decides.
public struct GlanceActions {
    let tiles: Set<GlanceVitalsTile.Kind>
    let onSelectTile: @MainActor (GlanceVitalsTile.Kind) -> Void
    let onBack: @MainActor () -> Void
    private let onOpenWindow: (@MainActor (WindowEntry) -> Void)?

    /// Makes the actions.
    ///
    /// - Parameters:
    ///   - tiles: The tiles that open a dropdown; the others are not buttons.
    ///   - onSelectTile: A tile was pressed.
    ///   - onBack: A dropdown's back button was pressed, or Command-[.
    ///   - onOpenWindow: "Open 16x Sight" or "Open System" was pressed, with where it leads. Without it there is no
    ///     footer, on the strip or in a dropdown.
    public init(
        tiles: Set<GlanceVitalsTile.Kind>,
        onSelectTile: @escaping @MainActor (GlanceVitalsTile.Kind) -> Void,
        onBack: @escaping @MainActor () -> Void,
        onOpenWindow: (@MainActor (WindowEntry) -> Void)?
    ) {
        self.tiles = tiles
        self.onSelectTile = onSelectTile
        self.onBack = onBack
        self.onOpenWindow = onOpenWindow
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
