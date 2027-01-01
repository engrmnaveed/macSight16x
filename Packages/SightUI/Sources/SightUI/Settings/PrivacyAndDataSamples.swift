// SPDX-License-Identifier: Apache-2.0

import SwiftUI

// Sample data and previews are for debug builds: previews and tests. A release build has neither.
#if DEBUG

    /// What the tab for privacy and data shows, for previews and tests. `PrivacyAndDataPageTests` (`SightPresentation`)
    /// holds each to what the app makes of `SightExplain`'s words, so a picture never says what the tab does not.
    enum PrivacyAndDataSamples {
        typealias Page = PrivacyAndDataPage

        /// Nothing was ever deleted, seven apps are on the list, and Sight checks for updates.
        static let page = page()

        /// The same page with another row for deleting, or another list of what leaves this Mac.
        static func page(_ yourData: Page.Act = delete(), requests: Page.Requests = requests) -> Page {
            Page(
                keeping: keeping,
                yourData: yourData,
                browsers: browsers(whileDeleting: yourData == deleting),
                requests: requests,
                footer: "No accounts, no telemetry, no advertising."
            )
        }

        static let keeping = Page.Keeping(
            title: "How long Sight keeps things",
            times: [
                Page.Fact(
                    title: "30 days",
                    text: """
                    Each connection Sight saw: which program, what it was connected to, and when. The folder each \
                    agent's session ran in. When Sight first and last saw that a program was connected to a place, \
                    counted from the last time.
                    """
                ),
                Page.Fact(
                    title: "31 days",
                    text: """
                    How many of each program's connections Sight saw, minute by minute, and what the program was \
                    connected to.
                    """
                ),
                Page.Fact(
                    title: "1 year",
                    text: """
                    How many of each program's connections Sight saw, hour by hour, and never an address. Agents' \
                    sessions. This Mac's vitals, by the hour after 31 days. When Sight was looking.
                    """
                ),
                Page.Fact(
                    title: "Not stored",
                    text: """
                    What the apps on your list of browsers are connected to, unless an agent opened them. Sight \
                    holds it in memory for up to 10 min after a connection ends. If Sight doesn't recognize a \
                    browser in time, an address can still be stored.
                    """
                ),
            ],
            note: """
            Sight clears out what is past its time once a day, while it runs. If Sight is seldom open, things stay \
            longer.
            """
        )

        // MARK: Deleting everything

        /// The row, with how the record stands.
        static func delete(_ status: String? = nil, isEnabled: Bool = true) -> Page.Act {
            Page.Act(
                title: "Your data",
                name: "Delete everything",
                caption: """
                Deletes what Sight recorded for this account: what each program was connected to and when, agents' \
                sessions, and this Mac's vitals. Your settings and your list of browsers stay. This can't be undone.
                """,
                status: status,
                button: "Delete everything…",
                isEnabled: isEnabled
            )
        }

        static let deleting = delete("Deleting. This can take a few minutes.", isEnabled: false)

        static let deletedNothing = delete(
            "Nothing was deleted: the disk needs more free space for that. Free some space, then try once more."
        )

        static let deletedWithCopiesLeft = delete(
            """
            Last deleted today at 09:12. Copies of things Sight deleted may still be in its files: the disk needs more \
            free space to clear them. Sight tries again while it's open.
            """
        )

        static let deletesNothingInDemoMode = delete("Demo mode deletes nothing.", isEnabled: false)

        static let deleteQuestion = SettingsQuestion(
            .deletingEverything,
            title: ActivityCellText(
                text: "Delete everything Sight recorded?",
                names: [],
                spoken: "Delete everything Sight recorded?",
                style: .heading
            ),
            lines: [
                """
                What each program was connected to and when, agents' sessions, and this Mac's vitals are deleted for \
                this account. Sight starts again from now.
                """,
                "Your settings and your list of browsers stay. Sight also keeps the time you did this.",
                "This can't be undone. A backup made earlier may still have a copy.",
            ],
            confirm: "Delete everything",
            cancel: "Cancel"
        )

        // MARK: Browsers

        static let browsers = browsers(whileDeleting: false)

        static func browsers(whileDeleting: Bool) -> Page.Act {
            Page.Act(
                title: "Browsers",
                name: "Browsers",
                caption: """
                Sight doesn't keep what the apps on your list of browsers are connected to, unless an agent opened \
                them. It treats 7 apps as browsers.
                """,
                status: whileDeleting ? "You can't change this list while Sight is deleting everything." : nil,
                button: "Show the list…",
                isEnabled: !whileDeleting
            )
        }

        // MARK: What leaves this Mac

        static let requests = requests([
            Page.Fact(
                title: "Check for updates automatically",
                text: """
                Once a day. A check says which version of Sight you have, and nothing else about this Mac. The server \
                also sees your internet address, as any server does.
                """
            ),
            anUpdate,
        ], ending: "Nothing else.", note: "Sight never sends what it records.")

        static let requestsWithChecksOff = requests([
            Page.Fact(title: "Check for updates automatically", text: "Off. Sight checks only when you ask."),
            anUpdate,
        ], ending: "Nothing else.", note: "Sight never sends what it records.")

        static let requestsFromSource = requests(
            [], ending: "Nothing.", note: "This copy was built from source, so it doesn't check for updates."
        )

        static let requestsInDemoMode = requests([], ending: "Nothing in demo mode.", note: nil)

        private static let anUpdate = Page.Fact(
            title: "An update you ask for",
            text: """
            Sight downloads it when you choose to update. The server it comes from sees your internet address too.
            """
        )

        private static func requests(_ items: [Page.Fact], ending: String, note: String?) -> Page.Requests {
            Page.Requests(title: "What leaves this Mac", items: items, ending: ending, note: note)
        }
    }

    /// The tab for privacy and data, for previews, the frame checks and the reference images.
    extension SettingsPreviewContent {
        /// The tab at its own height, as an image needs it.
        static func privacy(_ page: PrivacyAndDataPage = PrivacyAndDataSamples.page) -> PrivacyAndDataView {
            PrivacyAndDataView(
                page,
                question: nil,
                browsers: BrowserListSamples.list,
                actions: PrivacyAndDataActions(
                    deleting: PrivacyAndDataActions.Deleting(ask: {}, confirm: {}, cancel: {}),
                    browsers: BrowserListActions(add: {}, remove: { _ in }, confirm: {}, cancel: {}, closed: {})
                )
            )
        }

        /// A question in its sheet, at the sheet's width and its own height.
        static func question(_ question: SettingsQuestion) -> some View {
            SettingsQuestionView(question: question, confirm: {}, cancel: {})
                .frame(width: SettingsLayout.questionWidth)
                .fixedSize(horizontal: false, vertical: true)
        }

        /// The tab in its other states, one under another: everything being deleted in a copy that was built from
        /// source, copies left with the checks off, and demo mode, which deletes nothing.
        static func privacyStates() -> some View {
            VStack(spacing: 0) {
                privacy(PrivacyAndDataSamples.page(
                    PrivacyAndDataSamples.deleting, requests: PrivacyAndDataSamples.requestsFromSource
                ))
                privacy(PrivacyAndDataSamples.page(
                    PrivacyAndDataSamples.deletedWithCopiesLeft,
                    requests: PrivacyAndDataSamples.requestsWithChecksOff
                ))
                privacy(PrivacyAndDataSamples.page(
                    PrivacyAndDataSamples.deletesNothingInDemoMode, requests: PrivacyAndDataSamples.requestsInDemoMode
                ))
            }
        }
    }

    #Preview("E5 Privacy and data, light") {
        WindowPreviewFrame(scheme: .light) { SettingsPreviewContent.privacy() }
    }

    #Preview("E5 Privacy and data, dark") {
        WindowPreviewFrame(scheme: .dark) { SettingsPreviewContent.privacy() }
    }

#endif
