// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import Testing

/// What holds of every text of the help pages at once (M6-04), whatever a copy of Sight has and lacks.
struct HelpWordsTests {
    /// Every text that any copy shows.
    private static let texts = Set(HelpPart.everyMix.flatMap { HelpPages($0).everyText })

    /// What no text may have, each with why. The words are patterns, and case counts only where one says so.
    enum Refused: CaseIterable {
        /// A date or a version goes out of date in an app that a person keeps for years.
        case dateOrVersion
        /// The copy guide's words of alarm (§1, Calm and Factual).
        case alarm
        /// Its words of overclaiming, and hard rule 12's.
        case overclaiming
        /// Its words that only the system may say.
        case system
        /// What comes in a later version is not promised.
        case promise
        /// Sight sees that two are connected, and not who began it (views.md §20.1).
        case act
        /// Marks the copy guide does not use, and its "never the Sight".
        case marks

        var pattern: String {
            switch self {
            // A rate of the meter's may have a point in it, as in "5.0 KB/s".
            case .dateOrVersion: #"\b20\d\d\b|\b\d+\.\d+\b(?! [KM]B/s)|\b[Vv]ersion \d|\b(January|February|March|"#
                + #"April|June|July|August|September|October|November|December)\b"#
            case .alarm: #"(?i)\b(threat|attack|breach|alert|warning|suspicious|malicious|danger|malware|spy|spies)"#
            case .overclaiming: #"(?i)fully protected|blocks everything|impossible|sees everything|\bsecure|\bsafe\b|"#
                + #"\bprotects?\b|\bguarantee|nothing is left|\bno trace|permanently"#
            case .system: #"(?i)\b(grant|authoriz|allow access)"#
            case .promise: #"(?i)\b(soon|coming|upcoming|planned|not yet|later version|in the future|will)\b"#
            case .act: #"(?<!\b(?:is|are|was|were) )(?<!'s )\bconnected\b|\b(connects|visit|reached|contacted|talk)"#
            case .marks: #"[!’"]|\.\.|…\w|(?i)\bthe Sight\b"#
            }
        }

        func isIn(_ text: String) throws -> Bool {
            try NSRegularExpression(pattern: pattern)
                .firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
        }
    }

    @Test(arguments: Refused.allCases)
    func `no text has a word that is refused`(refused: Refused) throws {
        #expect(Self.texts.count > 120, "the pages have lost their texts")
        for text in Self.texts {
            #expect(try !refused.isIn(text), "\(text)")
        }
    }

    /// Sentences that must not get onto a page, so that each pattern is seen to work.
    @Test(arguments: [
        ("Written on 12 March, for Sight 1.0.", .dateOrVersion), ("Since 2026.", .dateOrVersion),
        ("From version 2 on.", .dateOrVersion), ("Sight warns of threats.", .alarm), ("A suspicious program.", .alarm),
        ("Sight sees everything.", .overclaiming), ("Your Mac is safe.", .overclaiming),
        ("Nothing is left of it.", .overclaiming), ("Sight grants access.", .system),
        ("Names are coming.", .promise), ("Sight will show names.", .promise),
        ("The places a program connected to.", .act), ("The sites a program visited.", .act),
        ("The Sight's window.", .marks), ("It works!", .marks), ("Click \"Settings\".", .marks), ("It’s here.", .marks),
    ] as [(String, Refused)])
    func `each of these is refused`(text: String, refused: Refused) throws {
        #expect(try refused.isIn(text))
    }

    @Test func `the names stand where they belong`() {
        let credit = HelpPages.whole.credit
        #expect(credit == """
        16x Sight is free and open source. It's made and maintained by Muhammad Naveed and affiliated with 16xBrains.
        """)
        // In a sentence the app is "Sight". Its whole name is there only within a button's own words.
        let named = Self.texts.map { text in
            [StatusItemText.openApp, UninstallText.rowButton].reduce(text) { $0.replacing($1, with: "") }
        }
        #expect(named.filter { $0.contains(SightProduct.name) } == [credit])
        #expect(Self.texts.filter { $0.contains("16xBrains") } == [credit])
    }

    /// Amounts are spoken of once: that Sight can't see them. And "how much" is in no text at all (copy guide §1,
    /// *Direct about limits*).
    @Test func `an amount is only what Sight can't see`() throws {
        let amounts = try #require(HelpPages.whole.text(.limits, "Amounts"))
        #expect(amounts.hasPrefix("Sight can't see the amount sent or received"))
        #expect(Self.texts.filter { $0.contains("amount") } == [amounts])
        #expect(!Self.texts.contains { $0.localizedCaseInsensitiveContains("how much") })
    }

    /// A sentence another part of Sight says too is that part's own. Were it written again here, the two would part.
    @Test func `what others say too is their own sentence`() throws {
        let whole = Set(HelpPages.whole.everyText)
        let welcome = try #require(FirstRunWords(.welcome).paragraphs.first)
        #expect(whole.isSuperset(of: [
            welcome, PrivacyAndDataText.footer, PrivacyAndDataText.whatLeaves, PrivacyAndDataText.keeping,
            PrivacyAndDataText.keepingNote, PrivacyAndDataText.browsers, WhatLeaves.recordStays,
            WhatLeaves.nothingElse, WhatLeaves.download.title, WhatLeaves.download.text,
            UpdateText.whatACheckSends, UpdateText.whatElseTheServerSees, UpdateAction.openDownloadPage.title,
            DeleteEverythingText.rowTitle, DeleteEverythingText.rowCaption,
        ]))
        for part in [
            BrowserListText.rowCaption(nil, formatter: Formats.formatter), "“\(StatusItemText.openApp)”",
            "“\(UninstallText.rowButton)”", "“\(HelpPage.Subject.meter.title)”", "“\(RowKey.notKept.text())”",
            "“\(ExposureKey.thisMacOnlyRow.text())”",
        ] {
            #expect(whole.contains { $0.contains(part) }, "\(part)")
        }
        // A copy built from source says what Settings says of it.
        let fromSource = WhatLeaves(.builtFromSource)
        let section = HelpPages([]).text(.leaves, "A check for updates")
        #expect(section == fromSource.note)
        #expect(HelpPages([]).text(.leaves, "Other requests")?.hasPrefix("\(fromSource.ending)\n") == true)
    }

    /// What Settings lists is what the page says: the same requests, and no other.
    @Test func `the page has a section for each request that Settings lists`() throws {
        let settings = WhatLeaves(.automatic(title: UpdateText.updateChecks, sentence: UpdateText.whatACheckSends))
        #expect(settings.items.count == 2)
        let headings = try #require(HelpPages.whole.page(.leaves)).sections.compactMap(\.heading)
        #expect(headings == ["A check for updates", settings.items[1].title, "Other requests"])
        #expect(HelpPages.whole.text(.leaves, "Other requests")?.hasPrefix("\(settings.ending)\n") == true)
    }
}
