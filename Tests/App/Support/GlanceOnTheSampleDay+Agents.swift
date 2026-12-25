// SPDX-License-Identifier: Apache-2.0

import AppKit
import Foundation
@testable import SightPresentation
@testable import SightUI
import SwiftUI
import Testing

/// The agents under the strip, as the tests read and press them.
extension GlanceOnTheSampleDay {
    /// The folder of this checkout that holds the agent registry and the public suffix list. The app has both among its
    /// resources, and these tests have no app around them.
    static let files: Bundle = {
        let checkout = URL(filePath: #filePath)
            .deletingLastPathComponent() // Support
            .deletingLastPathComponent() // App
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // the repository
        guard let folder = Bundle(url: checkout.appending(path: "Resources/Registry")) else {
            Issue.record("the folder of the registry and the suffix list could not be read")
            return .main
        }
        return folder
    }()

    /// Returns once the day has been read, with what Glance then lists.
    func readAgents() async throws -> GlanceActorList {
        await feed.agents.reads.reading?.value
        guard case let .listed(list) = feed.agents.actors else {
            throw NothingListed()
        }
        return list
    }

    /// Glance has no agents to list, or did not get to read them.
    struct NothingListed: Error {}

    /// The row that is open, or `nil` when none is.
    var openRow: AgentRow.Identity? {
        guard case let .listed(list) = feed.agents.actors, case let .row(row, _) = list.open else { return nil }
        return row
    }

    /// Presses the button of an agent's row, and returns once what it asked for was read.
    func press(_ row: GlanceActorRow) async throws {
        let toggle = try #require(actions.actors.toggle(row))
        toggle()
        await feed.agents.reads.reading?.value
    }

    // MARK: - How tall it is

    /// How tall Glance is with what it now shows.
    var height: CGFloat {
        get throws {
            try Self.height(of: #require(controller.shown?.hosting))
        }
    }

    /// How tall the same Glance would be with no agents handed to it.
    var heightWithoutAgents: CGFloat {
        get throws {
            try Self.heightWithoutAgents(#require(controller.shown?.hosting))
        }
    }

    /// How tall what a controller hosts is. The layout comes first, as in the app: the size alone does not take in a
    /// change that was just made.
    static func height(of hosting: NSHostingController<some View>) -> CGFloat {
        hosting.view.layoutSubtreeIfNeeded()
        return hosting.sizeThatFits(in: CGSize(width: GlanceWindow.width, height: .greatestFiniteMagnitude)).height
    }

    /// How tall the Glance of a controller would be with no agents handed to it.
    static func heightWithoutAgents(_ hosting: NSHostingController<GlanceRootView>) throws -> CGFloat {
        let root = hosting.rootView
        let content = try #require(root.feed.content)
        return height(of: NSHostingController(rootView: GlanceHanger(onHeightChange: { _ in }, content: {
            GlanceView(content, heightLimit: root.heightLimit, actions: root.actions)
        })))
    }
}
