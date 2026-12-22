// SPDX-License-Identifier: Apache-2.0

/// How the selection of the connections list moves, and when an open explanation closes (B10; views.md §15.8), as pure
/// rules the view applies and the window's state can apply too.
///
/// One connection is selected at a time, held by its identity, and while one is, the inspector's pane is open. So
/// clearing the selection is what closes the pane. The rules are the 4× activity table's (`ActivitySelection`), with an
/// explanation for each of several fields in place of one.
enum ConnectionSelection {
    /// The connection selected, if any, and the fact whose "?" is open.
    struct State: Sendable, Hashable {
        var selection: ConnectionListItem.Identity?
        var openHelp: InspectedFact.Kind?
    }

    /// What a key leaves, and whether it did anything, so a key that did nothing is left to whatever else would take
    /// it.
    struct Answer: Sendable, Hashable {
        let state: State
        let handled: Bool
    }

    /// After a click on a row: that connection, or none when it was the one selected; an open explanation closed.
    static func clicking(_ row: ConnectionListItem.Identity, from state: State) -> State {
        State(selection: row == state.selection ? nil : row)
    }

    /// After a click on a "?": its explanation open, in place of any other, or closed when it was the one open.
    static func asking(_ fact: InspectedFact.Kind, from state: State) -> State {
        State(selection: state.selection, openHelp: fact == state.openHelp ? nil : fact)
    }

    /// After Escape: an open explanation closes and the pane stays; otherwise the pane closes. Handled only when there
    /// was something to close.
    static func escaping(_ state: State) -> Answer {
        if state.openHelp != nil {
            return Answer(state: State(selection: state.selection), handled: true)
        }
        return Answer(state: State(), handled: state.selection != nil)
    }

    /// The list's answer to a key, in `drawn`, the connections in the order drawn: Up and Down move the selection, and
    /// close an open explanation when they move it; Escape as `escaping(_:)`.
    static func answering(
        _ key: ActivitySelection.Key,
        _ state: State,
        drawn: [ConnectionListItem.Identity]
    ) -> Answer {
        switch key {
        case .escape:
            return escaping(state)
        case let .move(step):
            guard let moved = ActivitySelection.row(step, from: state.selection, in: drawn) else {
                return Answer(state: state, handled: false)
            }
            return Answer(state: moved == state.selection ? state : State(selection: moved), handled: true)
        }
    }

    /// The state while `drawn` are the connections listed, or `nil` when no change is needed: a selection whose
    /// connection is no longer listed is cleared, so that the pane does not come back with it.
    static func keeping(_ state: State, in drawn: [ConnectionListItem.Identity]) -> State? {
        if let selection = state.selection, drawn.contains(selection) {
            return nil
        }
        return state == State() ? nil : State()
    }

    /// The state while the pane draws a "?" for the facts `explained`, or `nil` when no change is needed: an
    /// explanation whose "?" is no longer drawn closes, and the pane stays.
    static func offering(_ state: State, explained: Set<InspectedFact.Kind>) -> State? {
        guard let open = state.openHelp, !explained.contains(open) else { return nil }
        return State(selection: state.selection)
    }

    /// The state as the view leaves the screen, or `nil` when no change is needed: an open explanation closes, so that
    /// it does not open again with the pane. The selection is the window's to clear.
    static func leaving(_ state: State) -> State? {
        state.openHelp == nil ? nil : State(selection: state.selection)
    }

    /// What the pane draws for a selection: the inspected connection when it is the one selected, and nothing while
    /// it is another's, as it is for the moment between a click and the new one being made. One connection's facts are
    /// never drawn beside another's selected row.
    static func shown(
        _ inspected: InspectedConnection?,
        for selection: ConnectionListItem.Identity?
    ) -> InspectedConnection? {
        guard let inspected, inspected.id == selection else { return nil }
        return inspected
    }
}
