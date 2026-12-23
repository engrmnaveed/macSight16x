// SPDX-License-Identifier: Apache-2.0

@testable import SightExplain

/// The hold prompt's part of the lists (`docs/engineering/views.md` §12.11).
extension SentenceSourcesTests {
    static var holdKeys: [(id: String, key: any WordsKey)] {
        var all: [(id: String, key: any WordsKey)] = []
        all += HoldPromptKey.allCases.map { (id: "HoldPromptKey.\($0)", key: $0 as any WordsKey) }
        all += HoldPhrase.allCases.map { (id: "HoldPhrase.\($0)", key: $0 as any WordsKey) }
        all += HoldAnswerKey.allCases.map { (id: "HoldAnswerKey.\($0)", key: $0 as any WordsKey) }
        all += HoldLimitKey.allCases.map { (id: "HoldLimitKey.\($0)", key: $0 as any WordsKey) }
        all += HoldNoticeKey.allCases.map { (id: "HoldNoticeKey.\($0)", key: $0 as any WordsKey) }
        return all
    }

    static let holdRows: [Row] = [
        Row("HoldPromptKey.stopsIn", .guide, ["0:24"]),
        Row("HoldPromptKey.throughTool", .guide, ["curl"]),
        Row("HoldPromptKey.noContactBefore", .guide),
        Row("HoldPhrase.notRecognized", .guide),
        Row("HoldPhrase.morePorts", .guide, ["4"]),
        Row("HoldAnswerKey.back", .guide),
        Row("HoldAnswerKey.keepStopped", .guide),
        Row("HoldAnswerKey.allowOnce", .guide),
        Row("HoldAnswerKey.allowForSession", .guide),
        Row("HoldAnswerKey.addToScope", .guide),
        Row("HoldAnswerKey.showDetails", .guide),
        Row("HoldAnswerKey.nothingLeaves", .guide, ["Claude Code"]),
        Row("HoldAnswerKey.uploadGoesThrough", .guide),
        Row("HoldAnswerKey.untilItStops", .guide, ["Claude Code", "acme-api"]),
        Row("HoldAnswerKey.addToScopeStep", .frame),
        Row("HoldAnswerKey.pause", .frame, ["Claude Code"]),
    ]

    /// What the screen spec quotes in C1, the hold prompt.
    static func frameSentences() throws -> Set<String> {
        try Set(CopyGuideHoldTests.frame().matches(of: /"([^"\n]+)"/).map { String($0.output.1) })
    }

    /// What two lines of the guide list between middle dots: the buttons (§5) and who the sample hold is about (§8).
    static func guideLists() throws -> [String] {
        try ["**Buttons:** ", "- Who: "].flatMap { lead in
            try CopyGuide.line(startingWith: lead)
                .dropFirst(lead.count)
                .replacingOccurrences(of: "`", with: "")
                .components(separatedBy: " · ")
                .map { $0.hasSuffix(".") ? String($0.dropLast()) : $0 }
        }
    }
}
