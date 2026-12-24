// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import Testing

/// What holds of every sentence of Settings, Privacy and data at once (M6-16).
struct PrivacyAndDataRuleTests {
    /// Every sentence the page, its sheet and its questions can show, but for the updates' own.
    static func sentences() throws -> [String] {
        let context = BrowserListWordsTests.context
        var all = [
            PrivacyAndDataText.keeping, PrivacyAndDataText.keepingNote, PrivacyAndDataText.yourData,
            PrivacyAndDataText.browsers, PrivacyAndDataText.whatLeaves, PrivacyAndDataText.footer,
        ]
        all += KeepingRowTests.rows.flatMap { [$0.title, $0.text] }
        all += try deleting()
        all += try browsers(context)
        all += [WhatLeaves(.off(title: "")), WhatLeaves(.builtFromSource), WhatLeaves(.demoMode)]
            .flatMap { $0.items.flatMap { [$0.title, $0.text] } + [$0.ending] + ($0.note.map { [$0] } ?? []) }
        return all.filter { !$0.isEmpty }
    }

    private static func deleting() throws -> [String] {
        let question = DeleteEverythingQuestion()
        var standings: [RecordStanding] = [.opening, .notOpen, .open(deleted: SampleTime.now, leftovers: nil)]
        standings += RecordStanding.Leftovers.allCases.map { .open(deleted: SampleTime.now, leftovers: $0) }
        return try [
            DeleteEverythingText.rowTitle, DeleteEverythingText.rowCaption, DeleteEverythingText.rowButton,
            DeleteEverythingText.deleting, DeleteEverythingText.nothingDeleted, DeleteEverythingText.demoMode,
            question.title, question.confirm, question.cancel,
        ] + question.lines + standings.map { try #require(DeleteEverythingTextTests.line($0)) }
    }

    private static func browsers(_ context: SentenceContext) throws -> [String] {
        let orbit = ObservedString("Orbit")
        let clearings: [ListedBrowser.Clearing?] = [.underWay, .noRoom(needed: 1), .noRoom(needed: nil), .waiting, nil]
        let listed = ListedBrowser.Reason.allCases.map { BrowserListWordsTests.browser(1, "Orbit", $0) }
            + clearings.map { BrowserListWordsTests.browser(2, clearing: $0, isMissing: true) }
            + [BrowserListWordsTests.webPages]
        let rows = BrowserRow.rows(listed, context: context)
        let questions = [
            BrowserQuestion.adding(orbit, context: context), BrowserQuestion.removing(orbit, context: context),
        ]
        let refusals: [BrowserListRefusal] = try [
            .alreadyListed(orbit), .partOfMacOS(orbit), .sight, .knownAgent(Registry.entry("example-agent")),
            .isDefault(orbit), .unreadable(orbit), .notSaved,
        ]
        return [
            BrowserListText.rowTitle, BrowserListText.rowButton, BrowserListText.sheetTitle,
            BrowserListText.sheetCaption, BrowserListText.add, BrowserListText.remove, BrowserListText.done,
            BrowserListText.demoMode, BrowserListText.rowCaption(listed, formatter: context.formatter),
            BrowserListText.rowCaption(nil, formatter: context.formatter),
        ] + rows.flatMap { [$0.name.text, $0.reason, $0.note].compactMap(\.self) }
            + questions.flatMap { [$0.title.text, $0.confirm, $0.cancel] + $0.lines }
            + refusals.map { $0.sentence(context).text }
    }

    /// Sight looks at which connections there are, and does not see who opened one. So a program *was connected* to a
    /// place, and never connected to it, made a connection or reached a place.
    @Test func `no sentence says that a program opened a connection`() throws {
        let acts = [
            #"(?<!\b(?:is|are|was|were|last) )\bconnected\b"#, #"\bconnects?\b"#, #"\breach(?:es|ed)?\b"#,
            #"\bmade\b(?! earlier)"#,
        ]
        let act = try NSRegularExpression(pattern: acts.joined(separator: "|"), options: .caseInsensitive)
        for sentence in try Self.sentences() {
            let range = NSRange(sentence.startIndex..., in: sentence)
            #expect(act.firstMatch(in: sentence, range: range) == nil, "\(sentence)")
        }
    }

    /// 1.0 has no control, no recordings, no answers about programs and no export, and promises none.
    @Test func `no sentence speaks of what this version does not have`() throws {
        let words = [
            "allow", "block", "control", "stopped", "scope", "rule", "recording", "packet", "export", "answer",
            "coming", "soon", "version", "1.1", "registry", "server name",
        ]
        for sentence in try Self.sentences() {
            for word in words {
                #expect(!sentence.localizedCaseInsensitiveContains(word), "“\(word)” in: \(sentence)")
            }
        }
    }

    /// Copies can be left in the files, in a backup and on the disk itself, so no sentence says that all is gone.
    @Test func `no sentence promises that everything is gone`() throws {
        for sentence in try Self.sentences() {
            for words in ["is gone", "are gone", "nothing is left", "permanently", "completely", "for good", "erase"] {
                #expect(!sentence.localizedCaseInsensitiveContains(words), "\(sentence)")
            }
        }
    }

    @Test func `sight is called by its short name, and marks are the ones the copy guide uses`() throws {
        for sentence in try Self.sentences() {
            #expect(!sentence.contains(SightProduct.name), "\(sentence)")
            #expect(!sentence.contains("’") && !sentence.contains("..") && !sentence.contains("!"), "\(sentence)")
        }
    }
}
