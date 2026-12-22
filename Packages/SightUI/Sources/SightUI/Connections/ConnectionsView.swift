// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// A list of connections with the inspector beside it (B10; views.md §15.8): the list at the leading side, and while
/// one of its connections is selected, the inspector's pane at the trailing side, 640 wide and as high as the window.
/// With none selected the list has the whole width.
///
/// In a window too narrow for the pane beside a list that keeps its far end, the list becomes one column and the pane
/// takes the rest (`ConnectionsLayout.isNarrow`; the lead's ruling Q14, a proposal).
///
/// The selection and the open "?" are the window's, so that Escape closes the answer first and then the pane, and so
/// that both end when the window goes elsewhere. The view applies the rules (`ConnectionSelection`): it writes the
/// selection back to none when its connection leaves the list, and closes an answer whose "?" is no longer drawn.
/// It takes prebuilt values, words nothing and reads no clock.
public struct ConnectionsView: View {
    private let list: ConnectionList
    private let inspected: InspectedConnection?
    @Binding private var selection: ConnectionListItem.Identity?
    @Binding private var openHelp: InspectedFact.Kind?

    /// Makes the view of a list, with what the pane says of the selected connection once it is made, the connection
    /// selected in `selection`, and the fact whose "?" is open in `openHelp`.
    public init(
        _ list: ConnectionList,
        inspected: InspectedConnection?,
        selection: Binding<ConnectionListItem.Identity?>,
        openHelp: Binding<InspectedFact.Kind?>
    ) {
        self.list = list
        self.inspected = inspected
        _selection = selection
        _openHelp = openHelp
    }

    /// The selection and the open "?", as the rules read them.
    private var state: ConnectionSelection.State {
        ConnectionSelection.State(selection: selection, openHelp: openHelp)
    }

    /// Sets the selection and the open "?" to what a rule left.
    private func apply(_ state: ConnectionSelection.State) {
        if selection != state.selection {
            selection = state.selection
        }
        if openHelp != state.openHelp {
            openHelp = state.openHelp
        }
    }

    private func answer(_ key: ActivitySelection.Key) -> ConnectionSelection.Answer {
        let answer = ConnectionSelection.answering(key, state, drawn: list.items.map(\.id))
        apply(answer.state)
        return answer
    }

    public var body: some View {
        let drawn = list.items.map(\.id)
        let isPaneOpen = selection.map(drawn.contains) ?? false
        let shown = ConnectionSelection.shown(inspected, for: selection)
        GeometryReader { room in
            let width = room.size.width
            let pane = isPaneOpen ? ConnectionsLayout.paneWidth(content: width) : 0
            HStack(alignment: .top, spacing: 0) {
                ConnectionListView(
                    list: list,
                    state: state,
                    isPaneOpen: isPaneOpen,
                    showsHost: !isPaneOpen || !ConnectionsLayout.isNarrow(width: width),
                    onSelect: { apply(ConnectionSelection.clicking($0, from: state)) },
                    onKey: answer
                )
                .frame(width: max(0, width - pane))
                .frameProbe("list")
                if isPaneOpen {
                    ConnectionInspectorView(connection: shown, openHelp: openHelp) {
                        apply(ConnectionSelection.asking($0, from: state))
                    }
                    .frame(width: pane, height: room.size.height)
                }
            }
        }
        // Whatever holds the keyboard's focus in the list or the pane, a "?" included.
        .onKeyPress(.escape) { answer(.escape).handled ? .handled : .ignored }
        .onChange(of: drawn, initial: true) { _, drawn in
            if let kept = ConnectionSelection.keeping(state, in: drawn) {
                apply(kept)
            }
        }
        .onChange(of: shown?.explained, initial: true) { _, explained in
            if let explained, let closed = ConnectionSelection.offering(state, explained: explained) {
                apply(closed)
            }
        }
        .onDisappear {
            if let closed = ConnectionSelection.leaving(state) {
                apply(closed)
            }
        }
    }
}
