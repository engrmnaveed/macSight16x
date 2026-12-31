// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
@testable import SightPresentation
@testable import SightUI
import Testing

/// Sight keeps no place of a session whose program is a browser, or one the person treats as one. The Now page draws
/// such a session twice, as a row and in its lines, and neither may name a place of it, drawn or spoken, before the
/// look or after it (`GlanceActorsBrowserTests` has the same of Glance).
@Suite(.hangCeiling)
@MainActor
struct NowBrowserTests {
    typealias Glance = GlanceActorsBrowserTests

    /// All that the page draws and speaks of a day.
    static func words(_ stage: NowStage) throws -> [String] {
        let day = try stage.day()
        let status = stage.feed.page.status
        var all = [status?.sentence, status?.detail, day.notice, day.actors.more]
        for row in day.actors.rows {
            all += [row.name, row.project, row.line, row.places].map(AgentsDay.drawn)
            all += [row.length, NowSpoken.row(row).label, NowSpoken.row(row).value, NowSpoken.help(row)]
        }
        for entry in day.lines?.entries ?? [] {
            guard let line = entry.line else { continue }
            all += [String(line.text.characters), line.spoken, line.addresses?.more]
            all += line.addresses?.listed.map(\.text) ?? []
        }
        return all.compactMap(\.self)
    }

    /// With no look the day's own lines stand on the page, and after one those of what came since it: each is worded
    /// by itself, so each has to leave the place out.
    static func shown(_ day: GivenDay, isLooked: Bool, hasLook: Bool) async throws -> [String] {
        let look = hasLook ? NowLastLook.controlled(staysAt: AgentsDay.at(0, 1)) : NowLastLook.controlled()
        let stage = NowStage(look: look, isOfLooks: isLooked, source: { NowStage.given(day) })
        await stage.connect(.connected)
        await stage.show()
        #expect(try stage.day().lines?.heading == (hasLook ? .sinceYouLooked : .earlierToday))
        return try words(stage)
    }

    @Test(arguments: [false, true], [false, true])
    func `no row, line or spoken sentence names a place of a browser's session`(
        isLooked: Bool, hasLook: Bool
    ) async throws {
        for place in try Glance.places(isLooked: isLooked) {
            func words(isBrowser: Bool) async throws -> [String] {
                // The one connection alone: a line of another program's could have the same mark in its words.
                let day = try Glance.reading(to: place.destination, isLooked: isLooked, isBrowser: isBrowser).with {
                    let connections = $0.inputs.indices.filter { [inputs = $0.inputs] index in
                        guard case .connection = inputs[index] else { return false }
                        return true
                    }
                    for index in connections.dropFirst().reversed() {
                        $0.inputs.remove(at: index)
                    }
                }
                return try await Self.shown(day, isLooked: isLooked, hasLook: hasLook)
            }
            let kept = try await words(isBrowser: false)
            #expect(kept.contains { $0.lowercased().contains(place.mark) }, "\(place.mark) is there to be hidden")
            let hidden = try await words(isBrowser: true)
            #expect(!hidden.contains { $0.lowercased().contains(place.mark) }, "\(place.mark)")
            #expect(!hidden.contains { $0.lowercased().contains("drop") })
            // On a counted day its line has the amounts alone.
            let line = isLooked ? "Claude Code is online." : "Claude Code "
            #expect(hidden.contains { $0.hasPrefix(line) }, "\(hidden)")
        }
    }
}
