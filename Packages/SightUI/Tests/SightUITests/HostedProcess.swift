// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// Brings the test process into the state an app is in: SwiftUI has hosted a view in it.
///
/// It matters for the system's glass. SwiftUI draws glass into an image only in a process that has hosted a view, and
/// from then on it always does. The accessibility tests host views (`AccessibilityTree`), and tests run in any order.
/// So whatever draws pixels to check begins here, and draws the same whichever test ran before it (views.md §5.4).
@MainActor
enum HostedProcess {
    private static let hosting = NSHostingView(rootView: EmptyView())

    /// Hosts a view, once for the process.
    static func begin() {
        _ = hosting
    }
}
