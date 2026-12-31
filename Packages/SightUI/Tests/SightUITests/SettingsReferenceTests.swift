// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightUI
import SwiftUI
import Testing

/// The Settings window's tabs against reference images, in light and dark (docs/engineering/views.md §17.5): the
/// General tab (E1), also with Increase Contrast; every line the row for opening at login can have; the card for
/// updates in each of its shapes; the notices' text; the Menu bar tab (E2), as it is at first, with Increase
/// Contrast, and with other choices; and the tab for privacy and data (E5), also with Increase Contrast and in its
/// other states, with the question before everything is deleted and the sheet with the list of browsers. This guards
/// against change only: the lead compares each reference with its frame when it is recorded. An outline stands where
/// the system's switch is in a window.
@MainActor
struct SettingsReferenceTests {
    static func view(_ name: String) -> AnyView {
        switch name {
        case "settings-login-lines": AnyView(SettingsPreviewContent.loginItems())
        case "settings-updates": AnyView(SettingsPreviewContent.updateCards())
        case "settings-notices": AnyView(NoticesPreview())
        case "settings-menu-bar", "settings-menu-bar-contrast": AnyView(SettingsPreviewContent.menuBar())
        case "settings-menu-bar-arranged": AnyView(SettingsPreviewContent.menuBarArranged())
        case "settings-privacy", "settings-privacy-contrast": AnyView(SettingsPreviewContent.privacy())
        case "settings-privacy-states": AnyView(SettingsPreviewContent.privacyStates())
        case "settings-privacy-deleting":
            AnyView(SettingsPreviewContent.privacy(PrivacyAndDataSamples.page(PrivacyAndDataSamples.deleting)))
        case "settings-delete-question":
            AnyView(SettingsPreviewContent.question(PrivacyAndDataSamples.deleteQuestion))
        default: browsers(name) ?? AnyView(SettingsPreviewContent.general())
        }
    }

    /// The sheet with the list of browsers: with all of the list, or with a question at the sheet's own size.
    private static func browsers(_ name: String) -> AnyView? {
        let pages = [
            "settings-browsers": BrowserListSamples.list,
            "settings-browsers-refused": BrowserListSamples.refused,
            "settings-browsers-demo": BrowserListSamples.inDemoMode,
            "settings-browsers-adding": BrowserListSamples.adding,
            "settings-browsers-removing": BrowserListSamples.removing,
        ]
        return pages[name].map { AnyView(SettingsPreviewContent.browsers($0, isWhole: $0.question == nil)) }
    }

    static func render(
        _ name: String,
        scheme: ColorScheme,
        drawing: ReferenceImages.Drawing = .gpu
    ) throws -> CGImage {
        try WindowCheck.image(
            of: view(name), scheme: scheme, increasedContrast: name.hasSuffix("-contrast"), drawing: drawing
        )
    }

    nonisolated static let names = [
        "settings-general", "settings-general-contrast", "settings-login-lines", "settings-updates",
        "settings-notices", "settings-menu-bar", "settings-menu-bar-contrast", "settings-menu-bar-arranged",
        "settings-privacy", "settings-privacy-contrast", "settings-privacy-states", "settings-privacy-deleting",
        "settings-delete-question",
        "settings-browsers", "settings-browsers-refused", "settings-browsers-demo", "settings-browsers-adding",
        "settings-browsers-removing",
    ]

    @Test(
        .enabled(if: ReferenceImages.runs, Comment(rawValue: ReferenceImages.skipReason)),
        arguments: names, [ColorScheme.light, .dark]
    )
    func `the view still draws its reference`(name: String, scheme: ColorScheme) throws {
        try ReferenceImages.check(name, image: Self.render(name, scheme: scheme), scheme: scheme)
    }

    @Test(arguments: [ColorScheme.light, .dark])
    func `drawing the same view twice gives the same pixels`(scheme: ColorScheme) throws {
        let first = try Self.render("settings-general", scheme: scheme, drawing: .coreGraphics)
        let second = try Self.render("settings-general", scheme: scheme, drawing: .coreGraphics)
        let comparison = Comparison(first, second)
        #expect(try !#require(Pixels(first)).isUniform, "nothing was drawn")
        #expect(comparison.sameSize)
        #expect(comparison.largestDifference == 0)
    }

    /// The notices' text as wide as in the sheet, on the sheet's surface. What scrolls draws nothing into an image, so
    /// it is drawn on its own.
    private struct NoticesPreview: View {
        var body: some View {
            if let notices = SettingsPreviewContent.notices {
                NoticesText(notices: notices)
                    .frame(width: SettingsLayout.noticesSize.width)
                    .background(SightColor.surface1)
            }
        }
    }
}
