// SPDX-License-Identifier: Apache-2.0

import SwiftUI

// Sample data and previews are for debug builds: previews and tests. A release build has neither.
#if DEBUG

    /// What the sheet with the apps treated as browsers shows, for previews and tests. `BrowserListPageTests`
    /// (`SightPresentation`) holds each to what the app makes of `SightExplain`'s words. Meadow, Harbor and Orbit are
    /// made up. No row says that Sight found an app on a Mac.
    enum BrowserListSamples {
        typealias Page = BrowserListPage
        typealias Row = BrowserListPage.Row

        /// The seven browsers version 1.0 comes with, and macOS's web engine.
        static let known: [Row] = [
            "Safari", "Google Chrome", "Firefox", "Microsoft Edge", "Brave", "Arc", "Opera",
        ].enumerated().map { place, app in
            row(Int64(place + 1), name(app), "On Sight's own list.")
        } + [
            row(
                8,
                ActivityCellText(
                    text: "Web pages inside other apps", names: [], spoken: "Web pages inside other apps"
                ),
                "Shown with macOS's own web engine. On Sight's own list."
            ),
        ]

        /// Beside them, each other reason an app is there for, and most of what can be said of one.
        static let all: [Row] = known + [
            row(
                9, name("Meadow"), "Your default browser. It stays on the list while it is.",
                note: "Sight is clearing what it was connected to."
            ),
            row(10, name("Harbor"), "It was your default browser.", note: "Not found where it was.", canRemove: true),
            row(11, name("Orbit"), "You added it.", place: "/Applications/Orbit.app", canRemove: true),
            row(
                12, name("Orbit"), "You added it.",
                note: "Not cleared yet: the disk needs 1.2 GB free. Until then past connections stay hidden.",
                place: longPlace, canRemove: true
            ),
        ]

        /// A place that is longer than its line.
        static let longPlace = "/Volumes/Archive/Projects/2026/Autumn/Client work/Prototypes/Nightly builds/Browsers/"
            + "Unpacked/Release candidates/Orbit.app"

        static let list = page(all)

        /// An app that could not be added.
        static let refused = page(all, line: .refusal(ActivityCellText(
            text: "Sight knows Claude Code as an agent, so it can't be added. What agents are connected to is kept.",
            names: [12 ..< 23],
            spoken: """
            Sight knows “Claude Code” as an agent, so it can't be added. What agents are connected to is kept.
            """,
            style: .caption
        )))

        static let inDemoMode = page(
            known, line: .always("Demo mode doesn't change the list."), canChange: false
        )

        static let adding = page(all, canChange: false, question: SettingsQuestion(
            .addingABrowser,
            title: ActivityCellText(
                text: "Treat Orbit as a browser?", names: [6 ..< 11], spoken: "Treat Orbit as a browser?",
                style: .heading
            ),
            lines: [
                """
                Sight stops keeping what it is connected to, and clears what it was connected to before, unless an \
                agent opened it. That can't be undone.
                """,
                "When it was online is still kept. What an agent in it is connected to is kept too.",
                """
                Until the clearing is done, past connections of every app are hidden. With a large record that can \
                take minutes.
                """,
            ],
            confirm: "Add",
            cancel: "Cancel"
        ))

        static let removing = page(all, canChange: false, question: SettingsQuestion(
            .removingABrowser,
            title: ActivityCellText(
                text: "Stop treating Orbit as a browser?", names: [14 ..< 19],
                spoken: "Stop treating Orbit as a browser?", style: .heading
            ),
            lines: [
                """
                From now on Sight keeps what it is connected to, as for any other app. Nothing from before comes back.
                """,
            ],
            confirm: "Remove",
            cancel: "Cancel"
        ))

        // MARK: Making them

        static func page(
            _ rows: [Row], line: Page.Line? = nil, canChange: Bool = true, question: SettingsQuestion? = nil
        ) -> Page {
            Page(
                title: "Apps Sight treats as browsers",
                caption: """
                Sight keeps that these apps were online, and when, but not what they were connected to. If an agent \
                opens one of them itself, what it is connected to is kept with the agent. An app that isn't here is \
                kept like any other.
                """,
                rows: rows,
                line: line,
                buttons: Page.Buttons(add: "Add an app…", remove: "Remove…", done: "Done"),
                canChange: canChange,
                question: question
            )
        }

        /// A name alone, whole, as its cell has it. One of several words is spoken in quotation marks.
        private static func name(_ text: String, style: ActivityCellText.Style = .body) -> ActivityCellText {
            ActivityCellText(
                text: text,
                names: [0 ..< text.unicodeScalars.count],
                spoken: text.contains(" ") ? "“\(text)”" : text,
                style: style
            )
        }

        private static func row(
            _ id: Int64,
            _ app: ActivityCellText,
            _ reason: String,
            note: String? = nil,
            place: String? = nil,
            canRemove: Bool = false
        ) -> Row {
            Row(
                id: id,
                name: app,
                reason: reason,
                note: note,
                place: place.map { name($0, style: .dataSmall) },
                canRemove: canRemove
            )
        }
    }

    /// The sheet with the apps treated as browsers, for previews, the frame checks and the reference images.
    extension SettingsPreviewContent {
        /// The sheet with all of its list, as an image needs it, or at its own size.
        static func browsers(_ page: BrowserListPage, isWhole: Bool = true) -> some View {
            BrowserListView(
                page: page,
                isWhole: isWhole,
                actions: BrowserListActions(add: {}, remove: { _ in }, confirm: {}, cancel: {}, closed: {}),
                done: {}
            )
        }
    }

    #Preview("Browsers, light") {
        WindowPreviewFrame(scheme: .light) { SettingsPreviewContent.browsers(BrowserListSamples.list) }
    }

    #Preview("Browsers, dark") {
        WindowPreviewFrame(scheme: .dark) { SettingsPreviewContent.browsers(BrowserListSamples.list) }
    }

#endif
