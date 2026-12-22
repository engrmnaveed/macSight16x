// SPDX-License-Identifier: Apache-2.0

/// Which tiles of the strip open a dropdown, and what opens it (A3 §2; docs/engineering/views.md §6.11).
///
/// Only the tiles named here are buttons: a tile with no dropdown yet stays a readout, so nothing looks like a control
/// that does nothing.
public struct GlanceTileActions {
    private let kinds: Set<GlanceVitalsTile.Kind>
    private let returnsTo: GlanceVitalsTile.Kind?
    private let onSelect: @MainActor (GlanceVitalsTile.Kind) -> Void

    /// Makes the actions.
    ///
    /// - Parameters:
    ///   - kinds: The tiles that open a dropdown.
    ///   - returnsTo: The tile whose dropdown was just left, which takes the focus back; `nil` as Glance opens.
    ///   - onSelect: Opens a tile's dropdown.
    public init(
        kinds: Set<GlanceVitalsTile.Kind>,
        returnsTo: GlanceVitalsTile.Kind? = nil,
        onSelect: @escaping @MainActor (GlanceVitalsTile.Kind) -> Void
    ) {
        self.kinds = kinds
        self.returnsTo = returnsTo
        self.onSelect = onSelect
    }

    /// What pressing a tile does, or `nil` for a tile that is not a button.
    func action(for kind: GlanceVitalsTile.Kind) -> (@MainActor () -> Void)? {
        guard kinds.contains(kind) else { return nil }
        return { [onSelect] in onSelect(kind) }
    }

    /// The tile that takes the keyboard's focus as the strip appears: the one whose dropdown was just left, otherwise
    /// the first that is a button; `nil` when none is.
    func focused(among tiles: [GlanceVitalsTile]) -> GlanceVitalsTile.Kind? {
        let buttons = tiles.map(\.kind).filter(kinds.contains)
        return returnedTo(among: tiles) ?? buttons.first
    }

    /// The tile VoiceOver moves to as the strip appears: the one whose dropdown was just left. As Glance opens there is
    /// none, and VoiceOver starts where it starts in any window.
    func returnedTo(among tiles: [GlanceVitalsTile]) -> GlanceVitalsTile.Kind? {
        guard let returnsTo, kinds.contains(returnsTo), tiles.contains(where: { $0.kind == returnsTo }) else {
            return nil
        }
        return returnsTo
    }
}
