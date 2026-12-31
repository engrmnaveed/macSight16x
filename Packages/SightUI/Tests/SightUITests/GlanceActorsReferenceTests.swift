// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightUI
import SwiftUI
import Testing

/// Glance with the agents under its strip against reference images, in light and dark: A3 with every row closed, with a
/// row open, with that row under the pointer and with the line for what else is online open; F1's six states; a day
/// read less far than now; a day on which connections are only sampled; and with something that needs the person
/// (views.md §5.2, §16.2). This guards against change only: a person compares each reference with its frame when it is
/// recorded. See `ReferenceImages`.
@MainActor
struct GlanceActorsReferenceTests {
    nonisolated static let names = [
        "glance-actors", "glance-actors-day", "glance-actors-open", "glance-actors-open-short",
        "glance-actors-open-bot", "glance-actors-open-online", "glance-actors-pointed", "glance-actors-loading",
        "glance-actors-empty", "glance-actors-unavailable", "glance-actors-little", "glance-actors-much",
        "glance-actors-offline", "glance-actors-behind", "glance-actors-sampled", "glance-actors-needs-you",
    ]

    static func render(_ name: String, scheme: ColorScheme) throws -> CGImage {
        let shot = try #require(GlanceActorsPreviewContent.shots[name], "no reference is named \(name)")
        return try ReferenceImages.render(GlanceActorsPreviewContent.content(shot), scheme: scheme)
    }

    @Test func `every state has its reference`() {
        #expect(Set(Self.names) == Set(GlanceActorsPreviewContent.shots.keys))
    }

    @Test(
        .enabled(if: ReferenceImages.runs, Comment(rawValue: ReferenceImages.skipReason)),
        arguments: names, [ColorScheme.light, .dark]
    )
    func `the view still draws its reference`(name: String, scheme: ColorScheme) throws {
        try ReferenceImages.check(name, image: Self.render(name, scheme: scheme), scheme: scheme)
    }

    @Test(
        .enabled(if: ReferenceImages.runs, Comment(rawValue: ReferenceImages.skipReason)),
        arguments: [ColorScheme.light, .dark]
    )
    func `the row under the pointer with Increase Contrast`(scheme: ColorScheme) throws {
        let shot = try #require(GlanceActorsPreviewContent.shots["glance-actors-pointed"])
        let view = GlanceActorsPreviewContent.content(shot).environment(\.sightIncreasedContrast, true)
        let image = try ReferenceImages.render(view, scheme: scheme)
        try ReferenceImages.check("glance-actors-pointed-contrast", image: image, scheme: scheme)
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
