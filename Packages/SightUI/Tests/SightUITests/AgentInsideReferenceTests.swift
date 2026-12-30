// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightUI
import SwiftUI
import Testing

/// The mark "Agent inside" against reference images, in light and dark, each also with Increase Contrast (views.md
/// §5.2, §14.4): the group in the Agents list with its rows, at the first window and at the smallest; Glance's list of
/// what else is online; and Network by program. No frame draws any of them, so a picture says only what was recorded
/// (`ReferenceImages`).
@MainActor
struct AgentInsideReferenceTests {
    nonisolated static let names = [
        "inside-agents", "inside-agents-contrast", "inside-agents-minimum", "inside-glance", "inside-glance-contrast",
        "inside-network", "inside-network-contrast",
    ]

    static func view(_ name: String) -> AnyView {
        switch name.replacingOccurrences(of: "-contrast", with: "") {
        case "inside-agents":
            AnyView(AgentsPreviewContent.content(.list(AgentInsideSamples.list)))
        case "inside-agents-minimum":
            // The card alone, at its width in the smallest window: these are rows to try the room, of no one day.
            AnyView(AgentInsideSamples.long.map { AgentsMarkedCard(group: $0) }
                .environment(\.agentsScrolls, false)
                .frame(width: 704)
                .background(SightColor.surface0))
        case "inside-glance":
            AnyView(GlanceActorsPreviewContent.content(.init(actors: AgentInsideSamples.glance)).frame(width: 348))
        default:
            AnyView(NetworkPreviewContent.programs(AgentInsideSamples.programs, width: 704))
        }
    }

    static func image(_ name: String, _ scheme: ColorScheme) throws -> CGImage {
        try WindowCheck.image(of: view(name), scheme: scheme, increasedContrast: name.hasSuffix("-contrast"))
    }

    @Test(
        .enabled(if: ReferenceImages.runs, Comment(rawValue: ReferenceImages.skipReason)),
        arguments: names, [ColorScheme.light, .dark]
    )
    func `the mark still draws its reference`(name: String, scheme: ColorScheme) throws {
        try ReferenceImages.check(name, image: Self.image(name, scheme), scheme: scheme)
    }
}
