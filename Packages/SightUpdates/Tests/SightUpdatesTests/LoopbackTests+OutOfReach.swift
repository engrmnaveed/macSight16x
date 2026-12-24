// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightExplain
import SightPresentation
@testable import SightUpdates
import Testing

/// What a list says of a newer release, and what stands in this Mac's way.
private struct Need: Sendable, CustomTestStringConvertible {
    let element: String
    let obstacle: UpdateObstacle

    var testDescription: String {
        element
    }
}

extension LoopbackTests {
    /// A newer version is out, and this Mac can't take it. The library says "nothing found" then, and gives the reason
    /// with it. Sight says neither that it is up to date nor that nothing newer was found.
    @MainActor
    struct OutOfReach {
        /// No Mac has macOS 999, and none that runs these tests has macOS 9.
        private nonisolated static let needs: [Need] = [
            Need(
                element: "<sparkle:minimumSystemVersion>999.0</sparkle:minimumSystemVersion>",
                obstacle: .needsNewerMacOS(from: UpdateMacOS("999.0"))
            ),
            Need(
                element: "<sparkle:minimumSystemVersion>9999.0</sparkle:minimumSystemVersion>",
                obstacle: .needsNewerMacOS(from: nil)
            ),
            Need(
                element: "<sparkle:maximumSystemVersion>9.4</sparkle:maximumSystemVersion>",
                obstacle: .needsOlderMacOS(upTo: UpdateMacOS("9.4"))
            ),
        ]

        @Test(arguments: needs, [true, false])
        private func `a newer version that this Mac can't take is named with what it needs`(
            need: Need, isAutomatic: Bool
        ) async throws {
            let answers = MadeUpAnswers { .init(body: $0.newer(needing: need.element)) }
            try await withMadeUpApp(answers, isAutomatic: isAutomatic) { app, _ in
                app.updater.start()
                if !isAutomatic {
                    app.updater.check()
                }
                let said = try await app.end().filter { ![.began, .ended].contains($0) }
                let answer = try #require(said.first)
                guard case let .outOfReach(release, obstacle, _) = answer else {
                    Issue.record("the updater said \(answer)")
                    return
                }
                #expect(said.count == 1)
                #expect(release == UpdateRelease(version: "1.0.1", build: "4"))
                #expect(obstacle == need.obstacle)
            }
        }

        /// What it needs is met, so it is offered as any other.
        @Test func `a newer version that this Mac can take is offered, whatever it needs`() async throws {
            let met = "<sparkle:minimumSystemVersion>26.0</sparkle:minimumSystemVersion>"
            try await withMadeUpApp(.init { .init(body: $0.newer(needing: met)) }) { app, _ in
                app.updater.start()
                try await app.find()
            }
        }
    }
}
