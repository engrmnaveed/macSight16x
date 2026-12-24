// SPDX-License-Identifier: Apache-2.0

import SwiftUI

// Previews are for debug builds: previews and tests. A release build has none.
#if DEBUG

    /// The hold prompt as C1b draws it, for previews, the frame checks and the reference images.
    @MainActor
    enum HoldPreviewContent {
        /// Callbacks that do nothing.
        static let ignored = HoldPromptActions(answer: { _, _ in }, setAddingToScope: { _, _ in }, pause: { _ in })

        /// A prompt in a state, with its details closed or open.
        static func prompt(
            _ prompt: HoldPromptContent = HoldSamples.upload,
            state: HoldPromptState = HoldSamples.state,
            actions: HoldPromptActions = ignored,
            showsDetails: Bool = false
        ) -> some View {
            HoldPromptView(prompt, state: state, actions: actions, showsDetails: showsDetails)
        }

        /// A preview whose controls can be used: the step opens and closes, and the details do.
        struct Live: View {
            @State private var state = HoldSamples.state

            var body: some View {
                HoldPreviewContent.prompt(state: state, actions: HoldPromptActions(
                    answer: { _, _ in }, setAddingToScope: { adding, _ in state.isAddingToScope = adding },
                    pause: { _ in }
                ))
            }
        }
    }

    #Preview("C1b, to try") {
        HoldPreviewContent.Live()
    }

    #Preview("C1b, dark") {
        WindowPreviewFrame(scheme: .dark) { HoldPreviewContent.prompt() }
    }

    #Preview("C1b, light") {
        WindowPreviewFrame(scheme: .light) { HoldPreviewContent.prompt() }
    }

    #Preview("Details") {
        WindowPreviewFrame(scheme: .light) { HoldPreviewContent.prompt(showsDetails: true) }
    }

    #Preview("Add to scope") {
        WindowPreviewFrame(scheme: .light) { HoldPreviewContent.prompt(state: HoldSamples.adding) }
    }

    #Preview("Several connections") {
        WindowPreviewFrame(scheme: .light) { HoldPreviewContent.prompt(HoldSamples.several) }
    }

    #Preview("An address") {
        WindowPreviewFrame(scheme: .light) {
            HoldPreviewContent.prompt(HoldSamples.address, state: HoldSamples.passing)
        }
    }

    #Preview("A service") {
        WindowPreviewFrame(scheme: .light) { HoldPreviewContent.prompt(HoldSamples.service) }
    }

    #Preview("The program gave up") {
        WindowPreviewFrame(scheme: .light) { HoldPreviewContent.prompt(HoldSamples.gaveUp) }
    }

    #Preview("The agent exited") {
        WindowPreviewFrame(scheme: .light) { HoldPreviewContent.prompt(HoldSamples.exited) }
    }

    #Preview("Refused") {
        WindowPreviewFrame(scheme: .light) { HoldPreviewContent.prompt(state: HoldSamples.refused) }
    }

    #Preview("It keeps changing") {
        WindowPreviewFrame(scheme: .light) {
            HoldPreviewContent.prompt(HoldSamples.several, state: HoldSamples.changing)
        }
    }

    #Preview("It may have moved or been hidden") {
        WindowPreviewFrame(scheme: .light) { HoldPreviewContent.prompt(state: HoldSamples.moved) }
    }

    #Preview("A place that cannot be seen") {
        WindowPreviewFrame(scheme: .light) { HoldPreviewContent.prompt(HoldSamples.nowhere) }
    }

    #Preview("Names that are cut") {
        WindowPreviewFrame(scheme: .light) { HoldPreviewContent.prompt(HoldSamples.wide) }
    }

    #Preview("Add to scope, with every line") {
        WindowPreviewFrame(scheme: .light) { HoldPreviewContent.prompt(state: HoldSamples.addingWithEveryLine) }
    }

    #Preview("Long") {
        WindowPreviewFrame(scheme: .light) { HoldPreviewContent.prompt(HoldSamples.long, showsDetails: true) }
    }

    #Preview("Notices") {
        WindowPreviewFrame(scheme: .light) {
            VStack(spacing: SightSpacing.space4) {
                HoldNoticeView(HoldSamples.tooLate)
                HoldNoticeView(HoldSamples.notUndone)
            }
        }
    }

#endif
