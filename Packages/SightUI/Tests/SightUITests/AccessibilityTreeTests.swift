// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightUI
import SwiftUI
import Testing

/// How the tests' own window counts the sheets it is given (docs/engineering/views.md §5.4). The tests of Settings go
/// by that count, so a tab of Settings gives them here.
@Suite(.readsAccessibilityTree) @MainActor
struct AccessibilityTreeTests {
    /// The tab with a question in a sheet over it, or with none.
    private static func tab(_ question: SettingsQuestion?) -> some View {
        PrivacyAndDataView(
            PrivacyAndDataSamples.page,
            question: question,
            browsers: BrowserListSamples.list,
            actions: PrivacyAndDataActions(
                deleting: PrivacyAndDataActions.Deleting(ask: {}, confirm: {}, cancel: {}),
                browsers: BrowserListActions(add: {}, remove: { _ in }, confirm: {}, cancel: {}, closed: {})
            )
        )
    }

    private static func tree() -> AccessibilityTree {
        AccessibilityTree(
            tab(nil), size: CGSize(width: SettingsLayout.width, height: 1000), getsSheets: true
        )
    }

    /// SwiftUI gives the window the same sheet again on each of these.
    @Test(.timeLimit(.minutes(60)), arguments: AccessibilityTree.SystemNotice.allCases)
    func `a sheet that SwiftUI gives again is one sheet`(notice: AccessibilityTree.SystemNotice) async {
        let tree = Self.tree()
        #expect(tree.sheetsKeepingTheApp.isEmpty)
        tree.show(Self.tab(PrivacyAndDataSamples.deleteQuestion))
        while tree.sheetsKeepingTheApp.isEmpty, !Task.isCancelled {
            tree.settle()
            await Task.yield()
        }
        #expect(tree.sheetsKeepingTheApp == [true])
        tree.hear(notice)
        #expect(tree.sheetsKeepingTheApp == [true])
    }

    @Test func `another sheet is a second one, and each says whether it keeps the app from quitting`() {
        let tree = Self.tree()
        tree.putUpSheet(keepingTheApp: true)
        #expect(tree.sheetsKeepingTheApp == [true])
        tree.putUpSheet(keepingTheApp: true)
        #expect(tree.sheetsKeepingTheApp == [true, true])
        tree.putUpSheet(keepingTheApp: false)
        #expect(tree.sheetsKeepingTheApp == [true, true, false])
    }
}
