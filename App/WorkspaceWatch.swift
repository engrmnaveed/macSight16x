// SPDX-License-Identifier: Apache-2.0

import AppKit
import SightPresentation

/// AppKit asks the same question at logout and at Quit, sometimes again during the wait.
@MainActor
final class Termination {
    private(set) var ending: Task<Void, Never>?

    func request(_ end: @escaping @MainActor () async -> Void) -> NSApplication.TerminateReply {
        if ending == nil {
            ending = Task { await end() }
        }
        return .terminateLater
    }
}

/// Follows what the system tells the app about the meter: whether the displays sleep, whether the person's session is
/// switched out, and whether Increase Contrast is on. Documented workspace notifications only.
///
/// What it cannot be told, such as the item hidden behind others in a full menu bar, is left out rather than guessed
/// (docs/engineering/views.md §6.3). It lives as long as the app, so its observers are never removed.
@MainActor
final class WorkspaceWatch {
    private var observers: [any NSObjectProtocol] = []
    private var visibility = MeterVisibility()
    private let visibilityChanged: @MainActor (MeterVisibility) -> Void

    /// Starts watching. The meter is taken to be seen when the app starts, as an app is started in an active session.
    init(
        visibilityChanged: @escaping @MainActor (MeterVisibility) -> Void,
        increasedContrastChanged: @escaping @MainActor (Bool) -> Void,
        clockChanged: @escaping @MainActor @Sendable (Bool) -> Void
    ) {
        self.visibilityChanged = visibilityChanged
        observe(NSWorkspace.screensDidSleepNotification) { $0.screensAreAwake = false }
        observe(NSWorkspace.screensDidWakeNotification) { $0.screensAreAwake = true }
        observe(NSWorkspace.sessionDidResignActiveNotification) { $0.sessionIsActive = false }
        observe(NSWorkspace.sessionDidBecomeActiveNotification) { $0.sessionIsActive = true }
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { clockChanged(name == NSWorkspace.didWakeNotification) }
            })
        }
        for name: Notification.Name in [.NSCalendarDayChanged, .NSSystemClockDidChange, .NSSystemTimeZoneDidChange] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { clockChanged(false) }
            })
        }
        observers.append(center.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
            object: nil,
            queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                increasedContrastChanged(Self.increasedContrast)
            }
        })
    }

    /// Whether Increase Contrast is on now.
    static var increasedContrast: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
    }

    private func observe(_ name: Notification.Name, _ change: @escaping @MainActor (inout MeterVisibility) -> Void) {
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: name,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            // Delivered on the main queue, as asked.
            MainActor.assumeIsolated {
                guard let self else { return }
                change(&self.visibility)
                self.visibilityChanged(self.visibility)
            }
        })
    }
}
