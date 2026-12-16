// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightUI
import Testing

/// The row selected in Activity's table, which the window holds (views.md §13.11; the lead's ruling D14).
extension MainWindowStateTests {
    /// In Activity, Escape clears the table's selection, which closes its detail strip, whatever holds the keyboard's
    /// focus, and says it did; with nothing selected it does nothing and says so.
    @Test func `the Escape key in Activity clears the selection, and only then says it did`() {
        let state = MainWindowState(section: .activity)
        state.setDepth(.detail)
        state.activitySelection = ActivityLine.Identity(12)
        #expect(state.goBackOnEscape())
        #expect(state.activitySelection == nil)
        #expect(!state.goBackOnEscape(), "nothing selected: the key is left alone")
        #expect(state.section == .activity && state.depth == .detail)
    }

    /// With the selected row's explanation open, Escape closes it and leaves the selection; the next Escape clears the
    /// selection (the lead's ruling F7). Whatever holds the keyboard's focus, the window answers in that order.
    @Test func `the Escape key closes the explanation before it clears the selection`() {
        let state = MainWindowState(section: .activity)
        state.setDepth(.detail)
        state.activitySelection = ActivityLine.Identity(12)
        state.isActivityExplaining = true
        #expect(state.goBackOnEscape())
        #expect(state.activitySelection == ActivityLine.Identity(12) && !state.isActivityExplaining)
        #expect(state.goBackOnEscape())
        #expect(state.activitySelection == nil && !state.isActivityExplaining)
        #expect(!state.goBackOnEscape())
    }

    /// Leaving Activity, leaving 4× and opening the window again close the explanation with the selection.
    @Test func `the explanation closes with the selection`() {
        let state = MainWindowState(section: .activity)
        state.setDepth(.detail)
        for leave in [
            { state.select(.system) }, { state.shallow() }, { state.prepareForOpening() },
            { state.open(.system(.overview)) }, { state.showCPUDetail() },
        ] {
            state.select(.activity)
            state.setDepth(.detail)
            state.activitySelection = ActivityLine.Identity(12)
            state.isActivityExplaining = true
            leave()
            #expect(state.activitySelection == nil && !state.isActivityExplaining)
        }
    }

    /// The selection is Activity's at 4×: it is cleared when Activity is left, when it leaves 4×, when the CPU detail
    /// is opened from elsewhere and when the window opens again, so a strip never comes back on its own.
    @Test func `the selection is cleared when Activity is left or leaves 4×`() {
        let state = MainWindowState(section: .activity)
        state.setDepth(.detail)
        state.activitySelection = ActivityLine.Identity(12)
        state.setDepth(.detail)
        #expect(state.activitySelection == ActivityLine.Identity(12), "staying at 4× keeps it")
        state.shallow()
        #expect(state.activitySelection == nil, "1× has no table")
        state.deepen()
        state.activitySelection = ActivityLine.Identity(12)
        state.select(.system)
        #expect(state.activitySelection == nil)
        state.select(.activity)
        #expect(state.depth == .detail && state.activitySelection == nil)
        state.activitySelection = ActivityLine.Identity(12)
        state.showCPUDetail()
        #expect(state.activitySelection == nil)
        state.select(.activity)
        state.activitySelection = ActivityLine.Identity(12)
        state.prepareForOpening()
        #expect(state.activitySelection == nil)
    }
}
