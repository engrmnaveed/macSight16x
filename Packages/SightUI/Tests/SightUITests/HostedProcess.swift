// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// Makes every image renderer of these tests, in a process in which SwiftUI has hosted a view, as it always has in the
/// app's (views.md §5.1).
///
/// It matters for the system's glass. SwiftUI draws glass into an image only in a process that has hosted a view, and
/// from then on it always does. Tests run in any order and some of them host views, so a renderer made on its own would
/// draw glass or not by which test ran before it. `ImageSourceTests` holds that no other file makes one.
@MainActor
enum HostedProcess {
    /// A renderer of a view, with a view hosted before it.
    static func renderer<Content: View>(of view: Content) -> ImageRenderer<Content> {
        AccessibilityTree.hostOnce()
        return ImageRenderer(content: view)
    }
}
