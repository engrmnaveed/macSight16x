// SPDX-License-Identifier: Apache-2.0

import SwiftUI

// Previews are for debug builds: previews and tests. A release build has none.
#if DEBUG

    /// The first run's screens as the window shows them, for previews, the frame checks and the reference images.
    @MainActor
    enum FirstRunPreviewContent {
        /// Callbacks that do nothing.
        static let ignored = FirstRunActions(forward: {}, back: {})

        /// A screen, with the sample vitals or with none read yet.
        static func screen(
            _ page: FirstRunPage,
            vitals: GlanceVitalsModel? = GlanceSamples.calm,
            actions: FirstRunActions = ignored
        ) -> some View {
            FirstRunView(page, vitals: vitals, actions: actions) { StandInChoices() }
        }

        /// The last screen's choices in outline: a card with a row for each, as high as Settings' rows are, whose
        /// switches are neither on nor off. The rows themselves are Settings', and the window gives them.
        struct StandInChoices: View {
            private static let rows = [
                (name: SettingsText.loginItem, line: SettingsText.loginItem(.caption)),
                (name: "Check for updates automatically", line: FirstRunSamples.whatACheckSays),
            ]

            var body: some View {
                VStack(spacing: 0) {
                    ForEach(Self.rows.indices, id: \.self) { index in
                        if index > 0 {
                            HairlineDivider()
                        }
                        row(Self.rows[index].name, line: Self.rows[index].line)
                    }
                }
                .systemCard()
            }

            private func row(_ name: String, line: String) -> some View {
                HStack(spacing: SightSpacing.space3) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(verbatim: name)
                            .sightType(.body)
                            .foregroundStyle(SightColor.ink)
                        Text(verbatim: line)
                            .sightType(.caption)
                            .foregroundStyle(SightColor.ink2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Capsule()
                        .strokeBorder(SightColor.lineStrong, lineWidth: HairlineDivider.width)
                        .frame(width: SightSize.sizeRow2, height: SightSpacing.space5)
                }
                .padding(.horizontal, SightSpacing.space4)
                .padding(.vertical, SightSpacing.space2)
                .frame(minHeight: SightSize.sizeRow2)
            }
        }

        /// A preview whose buttons work.
        struct Live: View {
            @State private var shown = 0

            var body: some View {
                let kinds = FirstRunPage.Kind.allCases
                FirstRunPreviewContent.screen(FirstRunSamples.page(kinds[shown]), actions: FirstRunActions(
                    forward: { shown = min(shown + 1, kinds.count - 1) }, back: { shown = max(shown - 1, 0) }
                ))
            }
        }
    }

    #Preview("The first run, to try") {
        FirstRunPreviewContent.Live()
    }

    #Preview("Where apps and agents connect, light") {
        WindowPreviewFrame(scheme: .light) { FirstRunPreviewContent.screen(FirstRunSamples.connections) }
    }

    #Preview("Where apps and agents connect, dark") {
        WindowPreviewFrame(scheme: .dark) { FirstRunPreviewContent.screen(FirstRunSamples.connections) }
    }

#endif
