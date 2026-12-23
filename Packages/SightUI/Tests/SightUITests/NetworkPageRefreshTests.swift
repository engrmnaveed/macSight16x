// SPDX-License-Identifier: Apache-2.0

@testable import SightUI
import SwiftUI
import Testing

/// That the Network page asks for a newer one while it is shown and given a way to (views.md §15.6): the day's amounts
/// move on, and a page nobody asks to be newer would stand still, over midnight too.
///
/// An image's renderer starts the tasks of the view it draws, as a window does, so no window is needed. The limit is
/// for a page that never asks. It is a long one, because each call waits for its turn on the main actor behind every
/// test here that draws, and on a busy Mac those can take half an hour.
@Suite(.timeLimit(.minutes(60)))
@MainActor
struct NetworkPageRefreshTests {
    /// What the page can be when it is to ask, F4's states among them.
    enum Shown: String, CaseIterable {
        case beforeTheFirst, day, empty, unavailable

        @MainActor
        var page: NetworkPage? {
            switch self {
            case .beforeTheFirst: nil
            case .day: NetworkSamples.day
            case .empty: .empty(NetworkSamples.empty)
            case .unavailable: .unavailable(NetworkSamples.unavailable)
            }
        }
    }

    private static func view(_ shown: Shown, onRefresh: (@MainActor () -> Void)?) -> some View {
        NetworkPageView(page: shown.page, onRefresh: onRefresh)
            .environment(\.networkRefreshInterval, .milliseconds(5))
            .frame(width: NetworkPreviewContent.first.width, height: NetworkPreviewContent.first.height)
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

    @Test func `the app's page waits no more than a minute`() {
        let interval = EnvironmentValues().networkRefreshInterval
        #expect(interval > .zero && interval <= .seconds(60))
    }

    @Test(arguments: Shown.allCases)
    func `the page asks again and again, whatever it shows`(shown: Shown) async {
        let (asks, ask) = AsyncStream<Void>.makeStream()
        let renderer = ImageRenderer(content: Self.view(shown) { ask.yield() })
        #expect(renderer.cgImage != nil)
        #expect(await Self.askedTwice(asks))
        withExtendedLifetime(renderer) {}
    }

    /// The window gives the page no way to ask while Network cannot be seen, and one when it can.
    @Test func `a page that is given a way to ask later begins then`() async {
        let (asks, ask) = AsyncStream<Void>.makeStream()
        let renderer = ImageRenderer(content: Self.view(.day, onRefresh: nil))
        #expect(renderer.cgImage != nil)
        renderer.content = Self.view(.day) { ask.yield() }
        #expect(renderer.cgImage != nil)
        #expect(await Self.askedTwice(asks))
        withExtendedLifetime(renderer) {}
    }
}
