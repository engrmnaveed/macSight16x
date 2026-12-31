// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import Testing

/// `docs/design/help-pages.md` has the pages word for word (M6-04), so that who reviews the words reads what the app
/// says, and with each line which part of Sight it waits for.
struct HelpDocumentTests {
    private static let path = "docs/design/help-pages.md"
    private static let start = "<!-- The pages, as the code has them: HelpDocumentTests holds this part to it. -->"
    private static let end = "<!-- The end of that part. -->"

    /// The meter's own figures. That they are the ones the meter goes by is tested where the meter is, in
    /// `SightPresentation`, against this document.
    private static let meter = HelpFacts.Meter(
        oneCellOfCPU: 0.25, twoCellsOfCPU: 0.5, threeCellsOfCPU: 0.75, twoCellsOfMemory: 0.5,
        noCellOfNetwork: 1000, quietNetwork: 100_000, allCellsOfQuietNetwork: 32000
    )

    @Test func `the document has the pages as they are`() throws {
        let document = try ConnectionRowNameTests.file(Self.path)
        let after = try #require(document.components(separatedBy: "\(Self.start)\n\n").dropFirst().first, "no start")
        let written = try #require(after.components(separatedBy: "\n\n\(Self.end)").first).components(separatedBy: "\n")
        let pages = Self.lines()
        let differs = zip(written, pages).first { $0 != $1 }
        #expect(
            written == pages,
            """
            The first line that differs: “\(differs?.0 ?? "")” in the document, “\(differs?.1 ?? "")” in the code. The \
            whole, as the document should have it:
            \(pages.joined(separator: "\n"))
            """
        )
    }

    /// The update address is written nowhere, so neither the pages nor the document have one, or any other. The only
    /// ones a page has are those that the app's constants give: where the updates come from, and the app's identifier.
    @Test func `neither the pages nor the document name an address`() throws {
        let document = try ConnectionRowNameTests.file(Self.path)
        #expect(document.contains("The check goes to {the update address}."))
        let beforeMoving = try #require(UpdateText.whatLeaves(host: HelpFacts.madeUpHost))
        #expect(document.contains(Self.shown(beforeMoving)))
        // The other documents that this one leads to.
        #expect(Self.addresses(in: document.replacing(/[\w\-]+\.md\b/, with: "")).isEmpty)
        for text in Set(HelpPart.everyMix.flatMap { HelpPages($0).everyText }) {
            #expect(Self.addresses(in: Self.shown(text)).isEmpty, "\(text)")
        }
    }

    @Test(arguments: [
        "See https://a", "Write to mailto:someone", "The check goes to updates.example.", "It is at example.org/sight",
        "Go to WWW.Example.COM", "(sub.domain.example)", "It asks 203.0.113.7", "the appcast",
    ])
    func `an address is known by its shape`(text: String) {
        #expect(!Self.addresses(in: text).isEmpty)
    }

    /// What reads as an address: a scheme, a word with a dot in it and letters after the dot, as a host's name has, or
    /// four numbers with dots between them. Asked by the shape, so that no name has to be written here.
    private static func addresses(in text: String) -> [String] {
        let shape = /[a-z][a-z0-9+.\-]*:\S|[\w\-]\.[a-z]{2,}|\d+\.\d+\.\d+\.\d+|appcast/.ignoresCase()
        return text.matches(of: shape).map { String($0.output) }
    }

    // MARK: - The document's lines

    /// The pages of a copy with every part, and then what is said only where a part is missing.
    private static func lines() -> [String] {
        let whole = HelpPages(HelpFacts(Set(HelpPart.allCases), meter: meter), formatter: Formats.formatter)
        // For each part, the pages of a copy that has all the others.
        let lacking = HelpPart.allCases.map { part in
            (part, HelpPages(
                HelpFacts(Set(HelpPart.allCases).subtracting([part]), meter: meter), formatter: Formats.formatter
            ))
        }
        var lines = ["## \(HelpPages.title)", ""] + whole.introduction.flatMap { [$0, ""] }
        for page in whole.pages {
            lines += ["### \(page.title)", "", "*\(page.summary)*", ""]
            for section in page.sections {
                lines += section.heading.map { ["#### \($0)", ""] } ?? []
                for block in section.blocks {
                    let waits = lacking.filter { !Self.has($0.1, page.id, section.heading, block) }.map(\.0.rawValue)
                    lines += [Self.line(block) + (waits.isEmpty ? "" : " [\(waits.joined(separator: ", "))]"), ""]
                }
            }
        }
        lines += ["### Under the list of pages", "", whole.credit, ""]
        lines += ["### What VoiceOver calls the list", "", HelpPages.listName, ""]
        lines += ["### Said only without a part", ""]
        for (part, help) in lacking {
            let others = help.everyText.filter { !whole.everyText.contains($0) }
            lines += others.map { "- Without “\(part.rawValue)”: \(shown($0))" }
        }
        return lines
    }

    private static func has(
        _ help: HelpPages, _ page: HelpPage.Subject, _ heading: String?, _ block: HelpBlock
    ) -> Bool {
        help.page(page)?.sections.first { $0.heading == heading }?.blocks.contains(block) == true
    }

    private static func line(_ block: HelpBlock) -> String {
        switch block {
        case let .text(words): shown(words)
        case let .row(name, text): "- **\(name)**: \(shown(text))"
        case let .place(path): "`\(shown(path))`"
        case .openDownloadPage: "Button: “\(UpdateAction.openDownloadPage.title)”"
        }
    }

    /// With the two values in place of which the document says what they are.
    private static func shown(_ text: String) -> String {
        text.replacing(HelpFacts.madeUpHost, with: "{the update address}")
            .replacing(SightProduct.appBundleIdentifier, with: "{the app's identifier}")
    }
}
