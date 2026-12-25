// SPDX-License-Identifier: Apache-2.0

import Foundation

/// "What leaves this Mac": every request Sight makes, and what it doesn't ask for (M6-04).
///
/// What Settings says of the same (`WhatLeaves`) and what the updates say of themselves (`UpdateText`) is taken from
/// there. Whoever gives the app another request adds it here and there in the same change, or "Nothing else." is no
/// longer true. The lookup of the public address (VIT-4) is one of those: it is not built.
enum HelpLeaves {
    static func sections(_ facts: HelpFacts) -> [HelpSection] {
        let looks = facts.looks != nil
        let checks = facts.updates != nil
        return [
            HelpSection(nil, [.text(PrivacyAndDataText.footer), .text(WhatLeaves.recordStays)]),
            HelpSection(Words.check, facts.updates.map { check($0, facts) } ?? [.text(WhatLeaves.builtFromSource)]),
            HelpSection(WhatLeaves.download.title, [.text(WhatLeaves.download.text, if: checks)]),
            HelpSection(Words.other, [
                .text(checks ? WhatLeaves.nothingElse : WhatLeaves.nothing),
                .text(Words.lists, if: looks),
                .text(Words.browser),
                .text(Words.inView, if: looks && checks),
            ]),
        ].compactMap(\.self)
    }

    /// What a check sends and to whom, when it comes, and what whoever is asked can do.
    private static func check(_ updates: HelpFacts.Updates, _ facts: HelpFacts) -> [HelpBlock?] {
        [
            .text(UpdateText.whatACheckSends),
            .text(UpdateText.whatElseTheServerSees),
            UpdateText.whereACheckGoes(host: updates.host).map(HelpBlock.text),
            .text(UpdateText.whenTheFirstCheckComes, if: facts.hasFirstRun),
            .text(UpdateText.howToTurnChecksOff),
            .text(UpdateText.whoCanHoldAVersionBack),
            .text(UpdateText.howToCompare, if: updates.isReleased),
            updates.isReleased ? .openDownloadPage : nil,
        ]
    }
}

private enum Words {
    static let check = String(
        localized: "A check for updates",
        comment: "Help, What leaves this Mac: heading."
    )
    static let other = String(
        localized: "Other requests",
        comment: "Help, What leaves this Mac: heading. The first words under it are “Nothing else.” or “Nothing.”"
    )
    static let lists = String(
        localized: """
        The lists Sight recognizes agents and browsers by come with the app. Sight doesn't fetch newer ones. They come \
        with a new version of Sight.
        """,
        comment: "Help, What leaves this Mac, under “Other requests”."
    )
    static let browser = String(
        localized: """
        A page that you open from Sight, such as its source code, opens in your browser. What your browser sends is \
        between it and that site.
        """,
        comment: "Help, What leaves this Mac, under “Other requests”."
    )
    static let inView = String(
        localized: """
        Sight's own connections are in view, as any other app's are. A check for updates is short, so it can be missed.
        """,
        comment: "Help, What leaves this Mac, under “Other requests”: the page's last words."
    )
}
