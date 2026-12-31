// SPDX-License-Identifier: Apache-2.0

@testable import SightUI
import SwiftUI
import Testing

/// E6 and the parts without a frame. The sheet is composed over the page for the picture alone. ImageRenderer
/// cannot show an attached window. UninstallViewTests checks the actual sheet in an unshown window.
@MainActor
struct UninstallReferenceTests {
    private typealias Samples = UninstallSamples

    private var tab: some View {
        AdvancedSettingsView<String>(Samples.row, sheet: nil, ask: {}, press: { _ in })
    }

    @ViewBuilder private func view(_ name: String) -> some View {
        switch name {
        case "settings-advanced": tab
        case "uninstall-success": UninstallContentView(Samples.success) { _ in }
        case "uninstall-left": UninstallContentView(Samples.left) { _ in }
        default:
            ZStack(alignment: .top) {
                tab.opacity(WindowLayout.disabledSegmentOpacity)
                UninstallContentView(Samples.question(
                    shared: name == "uninstall-shared", demo: name == "uninstall-demo"
                )) { _ in }
                    .clipShape(RoundedRectangle(cornerRadius: SightRadius.radiusXl))
                    .overlay {
                        RoundedRectangle(cornerRadius: SightRadius.radiusXl)
                            .strokeBorder(SightColor.line, lineWidth: HairlineDivider.width)
                    }
                    .padding(.top, SightSpacing.space2)
            }
            .padding(SightSpacing.space4)
            .background(SightColor.surface3)
        }
    }

    nonisolated static let names = [
        "settings-advanced", "uninstall-question", "uninstall-shared", "uninstall-demo",
        "uninstall-success", "uninstall-left",
    ]

    @Test(
        .enabled(if: ReferenceImages.runs, Comment(rawValue: ReferenceImages.skipReason)),
        arguments: names, [ColorScheme.light, .dark]
    )
    func `the uninstall still draws its reference`(name: String, scheme: ColorScheme) throws {
        try ReferenceImages.check(name, image: WindowCheck.image(of: view(name), scheme: scheme), scheme: scheme)
    }
}
