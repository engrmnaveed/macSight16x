// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightUI
import SwiftUI
import Testing

/// The Agents section against reference images, in light and dark: B6 at 10:02 in the first window, with Increase
/// Contrast, at the smallest window, with every optional column and the Apps row open, with a notice under the list,
/// with an agent and a bot that Sight treats as browsers, and with agents that run inside apps; and F3's six states,
/// Very much also with a filter that keeps nothing (views.md §5.2, §14.4). This guards against change only: the lead
/// compares each reference with its frame (B6, F3) when it is recorded. See `ReferenceImages`.
@MainActor
struct AgentsReferenceTests {
    /// What a reference shows: a page in a content area, with what the window can do and which rows are open.
    @MainActor
    struct Shot {
        var page: AgentsPage?
        var size = AgentsPreviewContent.first
        var actions = AgentsActions.none
        var open: Set<AgentsGroup.Kind> = []
    }

    static var shots: [String: Shot] {
        let everything = AgentsPreviewContent.everything
        let minimum = AgentsPreviewContent.minimum
        let scoped = AgentsPage.list(AgentsSamples.listWithScopes)
        return [
            "agents-b6": Shot(page: .list(AgentsSamples.list)),
            "agents-b6-contrast": Shot(page: .list(AgentsSamples.list)),
            "agents-b6-minimum": Shot(page: .list(AgentsSamples.list), size: minimum),
            "agents-b6-full": Shot(page: scoped, actions: everything, open: [.apps]),
            "agents-b6-full-minimum": Shot(page: scoped, size: minimum, actions: everything),
            "agents-loading": Shot(page: nil),
            "agents-empty": Shot(page: .list(AgentsList(status: ""))),
            "agents-unavailable": Shot(page: .unavailable(AgentsSamples.unavailable)),
            "agents-unavailable-framed": Shot(page: .unavailable(AgentsSamples.unavailableFramed), actions: everything),
            "agents-very-little": Shot(page: .list(AgentsSamples.veryLittle)),
            "agents-very-much": Shot(page: .crowd(AgentsSamples.crowd), actions: everything),
            "agents-offline": Shot(page: .list(AgentsSamples.offline)),
            "agents-notice": Shot(page: .list(AgentsSamples.listWithNotice)),
            "agents-empty-notice": Shot(page: .list(AgentsSamples.emptyWithNotice)),
            "agents-no-match": Shot(page: .crowd(AgentsSamples.crowdNoMatch), actions: everything),
            "agents-browsers": Shot(page: .list(AgentsSamples.listWithBrowsers), size: minimum),
            "agents-inside": Shot(page: .list(AgentsSamples.listInsideApps), size: minimum),
        ]
    }

    static func render(_ name: String, scheme: ColorScheme) throws -> CGImage {
        let shot = try #require(shots[name], "no reference is named \(name)")
        let view = AgentsPreviewContent.content(shot.page, size: shot.size, actions: shot.actions, open: shot.open)
        return try WindowCheck.image(of: view, scheme: scheme, increasedContrast: name.hasSuffix("-contrast"))
    }

    nonisolated static let names = [
        "agents-b6", "agents-b6-contrast", "agents-b6-minimum", "agents-b6-full", "agents-b6-full-minimum",
        "agents-loading", "agents-empty", "agents-unavailable", "agents-unavailable-framed", "agents-very-little",
        "agents-very-much", "agents-offline", "agents-notice", "agents-no-match", "agents-empty-notice",
        "agents-browsers", "agents-inside",
    ]

    nonisolated static let listNotices = ["agents-notice", "agents-empty-notice"]

    @Test(.enabled(if: ReferenceImages.runs), arguments: listNotices, [ColorScheme.light, .dark])
    func `listed only`(name: String, scheme: ColorScheme) throws {
        try ReferenceImages.check(name, image: Self.render(name, scheme: scheme), scheme: scheme)
    }

    @Test(
        .enabled(if: ReferenceImages.runs, Comment(rawValue: ReferenceImages.skipReason)),
        arguments: names.filter { !listNotices.contains($0) }, [ColorScheme.light, .dark]
    )
    func `the view still draws its reference`(name: String, scheme: ColorScheme) throws {
        try ReferenceImages.check(name, image: Self.render(name, scheme: scheme), scheme: scheme)
    }

    /// Whatever the references are, they are not blank: each draws something, and the two themes differ.
    @Test(arguments: names)
    func `each state draws something, differently in light and dark`(name: String) throws {
        let light = try #require(Pixels(Self.render(name, scheme: .light)))
        let dark = try #require(Pixels(Self.render(name, scheme: .dark)))
        #expect(!light.isUniform && !dark.isUniform)
        #expect(light.bytes != dark.bytes)
    }
}
