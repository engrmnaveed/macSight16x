// SPDX-License-Identifier: Apache-2.0

import SightCore

#if DEBUG
    /// Only for pictures. UninstallPageTests compares these with what the packages give the app.
    enum UninstallSamples {
        typealias Page = UninstallPage<String>

        static let row = UninstallRow(
            heading: "Uninstall",
            title: "Remove \(SightProduct.name) from this Mac",
            caption: """
            Removes the app and its settings, and stops it opening at login. You choose whether what Sight recorded \
            for this account is deleted too.
            """,
            button: "Uninstall \(SightProduct.name)…"
        )

        private static func button(
            _ label: String, _ style: UninstallButtonStyle, _ consequence: String? = nil, enabled: Bool = true
        ) -> Page.Button {
            Page.Button(label, action: label, style: style, consequence: consequence, enabled: enabled)
        }

        static func question(shared: Bool = false, demo: Bool = false) -> Page {
            var lines = [
                "The app moves to the Trash.",
                "Its settings are deleted, and it no longer opens at login.",
                """
                What it recorded is yours to delete or keep: what each program was connected to and when, agents' \
                sessions, and this Mac's vitals.
                """,
            ]
            if shared {
                lines.append("Other accounts on this Mac lose the app too. What Sight recorded for them stays.")
            }
            return Page(
                title: "Uninstall \(SightProduct.name)?", lines: lines,
                caption: demo ? "Demo mode removes nothing." : nil,
                buttons: [
                    button(
                        "Uninstall and delete the data", .delete,
                        "This can't be undone. A backup made earlier may still have a copy.", enabled: !demo
                    ),
                    button(
                        "Uninstall and keep the data", .plain,
                        """
                        It stays in your Library folder, and Sight finds it if you install it again. Until then \
                        nothing in it is deleted, however old it gets.
                        """, enabled: !demo
                    ),
                    button("Cancel", .cancel, "Nothing changes."),
                ],
                dismiss: "Cancel"
            )
        }

        static let success = Page(
            title: "\(SightProduct.name) is removed",
            lines: ["The app is in the Trash.", "What it recorded for this account is deleted."],
            caption: """
            System Settings may still list Sight for a while, under Menu Bar and Login Items & Extensions. An app \
            can't remove those lines.
            """,
            buttons: [button("Done", .prominent)],
            dismiss: nil
        )

        private static let name = SightProduct.appBundleIdentifier
        static let left = Page(
            title: "The app is still here",
            lines: [
                "The app couldn't be moved to the Trash, so please delete it yourself.",
                """
                What it recorded for this account is deleted. Its folder stays, because it holds files that Sight \
                didn't make. Finder may hide them.
                """,
                "These couldn't be deleted:",
            ],
            paths: [
                "~/Library/Caches/\(name)",
                "~/Library/HTTPStorages/\(name)",
                "~/Library/HTTPStorages/\(name).binarycookies",
                "~/Library/Saved Application State/\(name).savedState",
                "~/Library/Preferences/\(name).plist",
            ],
            buttons: [button("Show in Finder", .plain), button("Quit", .prominent)],
            dismiss: nil
        )
    }
#endif
