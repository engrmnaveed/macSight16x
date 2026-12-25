// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
import Testing

/// What holds of every text of Settings, Privacy and data at once (M6-16; docs/engineering/views.md §20.1). The texts
/// are read from the files (`PageTexts`).
struct PrivacyAndDataRuleTests {
    /// What no text may claim.
    enum Claim: CaseIterable {
        /// That a program opened a connection or went to a place, or that an agent worked in a folder. Sight looks at
        /// which connections there are, and does not see who opened one: a program *was connected* to a place.
        case act
        /// That the connections kept are all there were. Sight looks at intervals: they are those it *saw*.
        case complete
        /// Anything 1.0 does not have: control, recordings, export, answers about programs, amounts, a service's name,
        /// the programs of other accounts. It is not promised for later either.
        case absent
        /// That everything is gone. Copies can be left in the files, in a backup and on the disk itself.
        case gone

        /// The words that claim it. "An agent opened it", or "them", is said of browsers and claims nothing: it is no
        /// connection that was opened.
        var words: [String] {
            switch self {
            case .act: [
                    #"(?<!\b(?:is|are|was|were|last) )\bconnected\b"#, #"\bconnect(?:s|ing)?\b"#,
                    #"\breach(?:es|ed)?\b"#, #"\bmade\b(?! earlier)"#, #"\bmakes?\b"#,
                    #"(?<!\ban agent )\bopen(?:s|ed)\b"#, #"\bopen(?:s|ed)\b(?! (?:(?:one of )?them|it)\b)"#,
                    #"\bvisit(?:s|ed)?\b"#, #"\bcontact(?:s|ed)?\b"#, #"\bwent\b"#, #"\btalk(?:s|ed)?\b"#,
                    #"\bwork(?:s|ed|ing)?\b"#,
                ]
            case .complete: [
                    #"\b(?:each|every|all) connections?\b(?! Sight saw)"#, #"\bhow many connections\b"#,
                ]
            case .absent: [
                    "allow", "block", "control", "stopped", "scope", "rule", "recording", "packet", "export", "answer",
                    "coming", "soon", "version", #"1\.1"#, "registry", "server name", "service's name", "pause",
                    #"\bheld\b"#, #"\bsent\b"#, "receive", "how much", "other accounts", #"\bnames? of\b"#,
                    "network visibility",
                ]
            case .gone: [
                    #"\b(?:is|are) gone\b"#, "nothing is left", "nothing remains", "no trace", "permanently",
                    "completely", "for good", "erase", "removed from this Mac", "no longer exist", "recover",
                ]
            }
        }

        /// The claims of a text.
        static func made(by text: String) throws -> Set<Claim> {
            let whole = NSRange(text.startIndex..., in: text)
            return try Set(allCases.filter { claim in
                let words = claim.words.joined(separator: "|")
                let pattern = try NSRegularExpression(pattern: words, options: .caseInsensitive)
                return pattern.firstMatch(in: text, range: whole) != nil
            })
        }
    }

    @Test func `no text claims what Sight does not see, does not have or can't promise`() throws {
        let texts = try PageTexts.all()
        #expect(texts.count > 60, "the files were not read")
        for text in texts {
            #expect(try Claim.made(by: text).isEmpty, "\(text)")
        }
    }

    /// Sentences that must never get onto the page, with what each claims.
    @Test(arguments: [
        ("Every connection a program opened.", [.act, .complete]),
        ("Each site a program visited.", [.act]),
        ("The places a program connected to.", [.act]),
        ("The servers a program contacted.", [.act]),
        ("Where each program went.", [.act]),
        ("Who each program talked to.", [.act]),
        ("Which program makes a connection.", [.act]),
        ("The places a program reached.", [.act]),
        ("The folders agents worked in.", [.act]),
        ("Which programs were connecting to what.", [.act]),
        ("What a program opened, and when it opened it.", [.act]),
        ("When an agent opened a connection.", [.act]),
        ("How many connections each program had, hour by hour.", [.complete]),
        ("Each connection: which program, and when.", [.complete]),
        ("How much each program sent and received.", [.absent]),
        ("What a program sent.", [.absent]),
        ("What a program received.", [.absent]),
        ("Sight can pause a program.", [.absent]),
        ("The programs Sight held.", [.absent]),
        ("Everything the programs of other accounts were connected to.", [.absent]),
        ("Hour by hour, with the service's name where Sight knows it.", [.absent]),
        ("The name of each server.", [.absent]),
        ("Turn on network visibility to see names.", [.absent]),
        ("Everything was deleted, and no trace of it remains.", [.gone]),
        ("Nothing remains.", [.gone]),
        ("What Sight recorded was removed from this Mac.", [.gone]),
        ("Everything Sight recorded no longer exists.", [.gone]),
        ("It can't be recovered by anyone.", [.gone]),
        (
            "Everything is gone. Every place a program connected to was blocked and exported.",
            [.act, .absent, .gone]
        ),
    ] as [(String, Set<Claim>)])
    func `each of these is refused, and for what it claims`(text: String, claims: Set<Claim>) throws {
        #expect(try Claim.made(by: text) == claims)
    }

    @Test func `sight is called by its short name, and marks are the ones the copy guide uses`() throws {
        for text in try PageTexts.all() {
            #expect(!text.contains(SightProduct.name), "\(text)")
            #expect(!text.contains("’") && !text.contains("..") && !text.contains("!"), "\(text)")
        }
    }

    /// The two ways a text is written, on one line and on several, with a value in it, and a comment that holds none.
    @Test func `a text is read from the code as a person reads it`() {
        let code = PageTexts.code(of: #"""
        /// String(localized: "Not this one.")
        static let one = String(
            localized: "Orbit's \"list\".",
            comment: "Not this."
        )
        LocalizedStringResource(
            """
            It treats \(count) apps \
            as browsers.
            """,
            comment: """
            Nor this.
            """
        )
        """#)
        #expect(PageTexts.places(in: code) == 2)
        #expect(PageTexts.texts(in: code) == ["Orbit's \"list\".", "It treats N apps as browsers."])
        // A text that is not written in place is not read, and is noticed.
        #expect(PageTexts.places(in: "String(localized: text)") == 1)
        #expect(PageTexts.texts(in: "String(localized: text)").isEmpty)
        // Nothing is left in quotes but the comment on it, and a space that joins two sentences.
        #expect(PageTexts.unread(in: code).isEmpty)
        #expect(PageTexts.unread(in: #"sentences.joined(separator: " ")"#).isEmpty)
    }

    /// Ways to write a text that no rule would read. Each is seen, so the test over the files fails for it.
    @Test(arguments: [
        #"String(localized: "delete.row", defaultValue: "Everything is gone.", comment: "Not this.")"#,
        #"NSLocalizedString("Everything is gone.", comment: "Not this.")"#,
        #"static let gone: LocalizedStringResource = "Everything is gone.""#,
        #"Text("Everything is gone.")"#,
        #"let gone = "Everything is gone.""#,
        #"String(localized: "It is \(isGone ? "gone" : "there").", comment: "Not this.")"#,
    ])
    func `a text written another way does not pass unseen`(code: String) {
        #expect(PageTexts.unread(in: code).count == 1)
    }
}
