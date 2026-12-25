// SPDX-License-Identifier: Apache-2.0

@testable import SightPresentation
import Testing

/// The count the windows share (docs/engineering/views.md §17.4): what the app is told, and when.
@Suite(.hangCeiling)
@MainActor
struct OpenWindowsTests {
    /// The policies the app was told to set, in order.
    @MainActor
    private final class Told {
        var policies: [WindowPresence.Policy] = []
    }

    private let told = Told()

    private func count() -> OpenWindows {
        OpenWindows { [told] in told.policies.append($0) }
    }

    @Test func `nothing is told before a window opens`() {
        _ = count()
        #expect(told.policies.isEmpty)
    }

    /// The case a count in each controller would get wrong: Settings closes while the main window is still open.
    @Test func `closing one window leaves Sight a regular app while another is open`() {
        let windows = count()
        windows.opened(.main)
        windows.opened(.settings)
        windows.closed(.settings)
        #expect(told.policies == [.regular])
        #expect(windows.isOpen(.main) && !windows.isOpen(.settings))
        windows.closed(.main)
        #expect(told.policies == [.regular, .accessory])
        #expect(!windows.isOpen(.main))
    }

    /// What the Dock icon brings forward. Going from one window to the other changes no policy.
    @Test func `the window in front is the one a person went to last, of those that are open`() {
        let windows = count()
        #expect(windows.front == nil)
        windows.opened(.settings)
        #expect(windows.front == .settings)
        windows.opened(.main)
        windows.cameForward(.settings)
        #expect(windows.front == .settings)
        windows.closed(.settings)
        #expect(windows.front == .main)
        #expect(told.policies == [.regular])
    }

    @Test func `showing a window that is open already tells nothing`() {
        let windows = count()
        windows.opened(.settings)
        windows.opened(.settings)
        #expect(told.policies == [.regular])
        windows.closed(.settings)
        windows.closed(.settings)
        #expect(told.policies == [.regular, .accessory])
    }
}
