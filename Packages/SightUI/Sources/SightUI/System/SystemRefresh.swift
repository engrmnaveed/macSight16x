// SPDX-License-Identifier: Apache-2.0

/// Calls something again and again for as long as a task lives: how System asks for its words to be worked out again
/// at least once a minute while it is shown (`SystemOverviewView.refreshInterval`).
///
/// The view starts it with `.task`, so it runs while the view is in the window and is cancelled when it leaves.
enum SystemRefresh {
    /// Waits `interval`, calls `perform`, and again, until the task is cancelled.
    static func every(_ interval: Duration, perform: @MainActor () -> Void) async {
        while !Task.isCancelled {
            do {
                try await Task.sleep(for: interval)
            } catch {
                return
            }
            await perform()
        }
    }
}
