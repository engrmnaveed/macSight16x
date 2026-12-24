// SPDX-License-Identifier: Apache-2.0

import AppKit

/// What VoiceOver is asked to say by itself, for what changes with no key or press of the person's on it.
@MainActor
enum Announcement {
    /// Has VoiceOver say it, before whatever else waits to be said.
    static func post(_ words: String) {
        NSAccessibility.post(element: NSApplication.shared, notification: .announcementRequested, userInfo: [
            .announcement: words,
            .priority: NSAccessibilityPriorityLevel.high.rawValue,
        ])
    }
}
