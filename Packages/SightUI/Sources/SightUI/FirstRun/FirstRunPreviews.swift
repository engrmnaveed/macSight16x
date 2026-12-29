// SPDX-License-Identifier: Apache-2.0

import SwiftUI

// Previews are for debug builds: previews and tests. A release build has none.
#if DEBUG

    /// The first run's screens as the window shows them, for previews, the frame checks and the reference images.
    @MainActor
    enum FirstRunPreviewContent {
        /// Callbacks that do nothing.
        static let ignored = FirstRunActions(forward: {}, back: {})

        /// A screen, with the sample vitals or with none read yet, and with the choices of a new copy on the last one:
        /// in demo mode, which the page's notice says, those of demo mode.
        static func screen(
            _ page: FirstRunPage,
            vitals: GlanceVitalsModel? = GlanceSamples.calm,
            login: LoginItemRow.Line? = nil,
            actions: FirstRunActions = ignored
        ) -> some View {
            let isDemo = page.notice != nil
            return FirstRunView(page, vitals: vitals, actions: actions) {
                FirstRunChoices(
                    loginItem: SettingsPreviewContent.loginItem(login ?? (isDemo ? .demoMode : .caption)),
                    updates: (isDemo ? UpdateSamples.settingsInDemoMode : UpdateSamples.settings).automatic,
                    actions: FirstRunChoiceActions(
                        setLoginItem: { _ in }, openLoginItems: {}, setAutomaticUpdates: { _ in }
                    )
                )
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
