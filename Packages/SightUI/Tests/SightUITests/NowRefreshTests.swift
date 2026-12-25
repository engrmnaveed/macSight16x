// SPDX-License-Identifier: Apache-2.0

@testable import SightUI
import SwiftUI
import Testing

/// That the Now page asks for a newer one while it is shown and given a way to (docs/engineering/views.md §16.4): a
/// page nobody asks to be newer would go on saying "1 min ago", and that somebody runs who has stopped.
///
/// An image's renderer starts the tasks of the view it draws, as a window does, so no window is needed. The limit is
/// for a page that never asks. It is a long one, because each call waits for its turn on the main actor behind every
/// test here that draws, and on a busy Mac those can take half an hour.
@Suite(.timeLimit(.minutes(60)))
@MainActor
struct NowRefreshTests {
    /// What the page can be when it is to ask.
    enum Shown: String, CaseIterable {
        case loading, day, empty, unavailable

        @MainActor
        var page: NowPage {
            switch self {
            case .loading: NowSamples.loading
            case .day: NowSamples.calm
            case .empty: NowSamples.empty
            case .unavailable: NowSamples.unavailable
            }
        }
    }

    private static func view(_ shown: Shown, onRefresh: (@MainActor () -> Void)?) -> some View {
        NowSectionView(
            page: shown.page, tiles: GlanceSamples.tiles, window: NowPreviewContent.window, onRefresh: onRefresh
        )
        .environment(\.nowRefreshInterval, .milliseconds(5))
        .frame(width: NowPreviewContent.first.width, height: NowPreviewContent.first.height)
    }

    /// Whether the page asked twice, or false once the test was cancelled by its limit.
    private static func askedTwice(_ asks: AsyncStream<Void>) async -> Bool {
        var made = 0
        for await _ in asks {
            made += 1
            if made == 2 {
                return true
            }
        }
        return false
    }

    @Test func `the app's page asks once a minute`() {
        let interval = EnvironmentValues().nowRefreshInterval
        #expect(interval == .seconds(60))
    }

    @Test(arguments: Shown.allCases)
    func `the page asks again and again, whatever it shows`(shown: Shown) async {
        let (asks, ask) = AsyncStream<Void>.makeStream()
        let renderer = HostedProcess.renderer(of: Self.view(shown) { ask.yield() })
        #expect(renderer.cgImage != nil)
        #expect(await Self.askedTwice(asks))
        withExtendedLifetime(renderer) {}
    }

    /// The window gives the page no way to ask while Now cannot be seen, and one when it can.
    @Test func `a page that is given a way to ask later begins then`() async {
        let (asks, ask) = AsyncStream<Void>.makeStream()
        let renderer = HostedProcess.renderer(of: Self.view(.day, onRefresh: nil))
        #expect(renderer.cgImage != nil)
        renderer.content = Self.view(.day) { ask.yield() }
        #expect(renderer.cgImage != nil)
        #expect(await Self.askedTwice(asks))
        withExtendedLifetime(renderer) {}
    }
}
