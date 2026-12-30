// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightUI
import SwiftUI
import Testing

/// The Now page as VoiceOver, Voice Control and Switch Control get it, read from the accessibility tree
/// (docs/engineering/views.md §5.4, §16.4): the status first, then the agents, the lines and the vitals, each of them
/// one element; two controls, each its own; and nothing said of a day of looks that a look cannot see.
@Suite(.readsAccessibilityTree) @MainActor
struct NowAccessibilityTests {
    /// What was pressed, in order.
    @MainActor
    private final class Pressed {
        var log: [String] = []

        var actions: NowActions {
            NowActions(openActivity: { self.log.append("activity") }, openAgents: { self.log.append("agents") })
        }
    }

    private let pressed = Pressed()

    private func tree(_ page: NowPage) -> AccessibilityTree {
        let shot = NowPreviewContent.Shot(page: page)
        return AccessibilityTree(
            NowPreviewContent.whole(shot, actions: pressed.actions), size: CGSize(width: 972, height: 1200)
        )
    }

    /// What each element is heard as: its label, then its value.
    private func heard(_ page: NowPage) -> [String] {
        tree(page).elements.map { [$0.label, $0.value].filter { !$0.isEmpty }.joined(separator: ": ") }
            .filter { !$0.isEmpty }
    }

    private static let vitals = [
        "Vitals", "CPU: 23%, steady", "Memory: 61%, steady",
        "Network: Received, 4.2 megabytes per second, rising. Sent, 310 kilobytes per second, steady.",
        "Battery: 78%, steady",
    ]

    @Test func `the page is read from the status to the vitals`() {
        #expect(heard(NowSamples.calm) == [
            "All quiet., 2 agents are working. Nothing new since 9:40 AM.",
            "Working now", "Working now",
            "Claude Code, “acme-api” · 50 min: Talking to Anthropic. 14 services, 2 new",
            "Claude Code, “storefront-web” · 1 h 15 min: Talking to Anthropic. 5 services",
            "OpenClaw, Always on · 19 days: Talking to Telegram. Today: at least 9 services",
            "Since you last looked", "Since you last looked", "See all activity",
            "Claude Code is talking to Anthropic.: 1 min ago", "Cursor received 4.1 MB from GitHub.: 4 min ago",
            "Claude Code sent 64 KB to Acme staging.: 11 min ago", "Cursor sent 240 KB to Figma.: 15 min ago",
            "Claude Code received 96 KB from Postgres on this Mac.: 18 min ago",
        ] + Self.vitals)
    }

    @Test func `the status and the two headings are headings`() {
        let headings = tree(NowSamples.calm).elements.filter { $0.role == "AXHeading" }
        #expect(headings.count == 3)
    }

    @Test func `the link and the button each report their own press`() throws {
        let tree = tree(NowSamples.veryMuch)
        #expect(tree.buttons.map(\.label) == ["Open Agents to see all of them", "See all activity"])
        for label in ["See all activity", "Open Agents to see all of them"] {
            let button = try #require(tree.button(label), "\(label)")
            #expect(button.press(), "\(label) cannot be pressed")
            #expect(button.frame.width >= 28 && button.frame.height >= 28, "\(label) is \(button.frame.size)")
        }
        #expect(pressed.log == ["activity", "agents"])
    }

    /// Neither an agent's row nor a line opens anything, so neither says that it can be pressed.
    @Test func `a row and a line are no buttons`() {
        #expect(tree(NowSamples.calm).buttons.map(\.label) == ["See all activity"])
        #expect(tree(NowSamples.noLines).buttons.isEmpty)
    }

    /// Activity's lines may open to what they stand for. Here they open nothing, so nothing is heard to be open or
    /// closed, whatever Activity's own element says.
    @Test func `nothing on the page is heard to be open or closed`() {
        for page in [NowSamples.calm, NowSamples.firstLook, NowSamples.sampled, NowSamples.behind] {
            for word in heard(page) {
                #expect(!word.contains(AgentsText.collapsed) && !word.contains(AgentsText.expanded), "\(word)")
            }
        }
    }

    /// The one kind of line that Activity's page opens. Here it has no control, and what it opens to is not heard.
    @Test func `a line that stands for addresses is a line like the rest`() {
        let page = NowPage(status: nil, content: .listed(NowDay(
            actors: NowActorList(heading: .runningNow, rows: []), lines: NowSamples.lines([ActivitySamples.openLine])
        )))
        #expect(ActivitySamples.openLine.addresses != nil)
        let words = heard(page)
        #expect(words.contains { $0.hasPrefix("Claude Code was connected to 13 addresses.") })
        #expect(!words.contains { $0.contains(AgentsText.collapsed) || $0.contains("198.51.100") }, "\(words)")
        #expect(tree(page).buttons.map(\.label) == ["See all activity"])
    }

    /// A name and a project can be cut, and the help tag is where both are whole.
    @Test func `each row has its help tag`() throws {
        for page in [NowSamples.calm, NowSamples.sampled] {
            guard case let .listed(day) = page.content else {
                Issue.record("the page has no day")
                continue
            }
            let elements = tree(page).elements
            for row in day.actors.rows {
                let element = try #require(elements.first { $0.label == NowSpoken.help(row) }, "\(row.id)")
                #expect(element.help == NowSpoken.help(row))
            }
        }
    }

    @Test func `the states are read as one thing each`() {
        #expect(heard(NowSamples.loading) == ["Loading status", "Working now, loading"] + Self.vitals)
        #expect(heard(NowPage(status: nil, content: .loading(.runningNow)))[1] == "Running now, loading")
        #expect(heard(NowSamples.unavailable) == [
            "Vitals are live.", "Connections aren't visible yet.",
        ] + Self.vitals)
        #expect(heard(NowSamples.empty).dropFirst().first?.hasPrefix("Nothing yet. Activity appears here") == true)
        let earlier = heard(NowSamples.noAgents)
        #expect(earlier[1] == "Earlier today")
        #expect(earlier.contains(
            "Sight wasn't running from 3:25\u{202F}AM to 7:41\u{202F}AM.: 7:41\u{202F}AM"
        ))
        let behind = heard(NowSamples.behind)
        #expect(behind.contains { $0.hasPrefix("Sight has read connections only through 8:00 AM") })
        #expect(behind.contains("Running") && !behind.contains { $0.contains("now") && !$0.hasPrefix("Sight") })
    }

    /// Where connections are only looked at now and then, nothing that is heard says that anyone talks, works or is
    /// idle, or that all is quiet: a look sees none of it (the lead's rulings N1 and N2 on M2-14).
    @Test func `on a day of looks nothing is heard of talk or of work`() {
        let words = heard(NowSamples.sampled)
        #expect(Array(words.prefix(6)) == [
            "Vitals are live., 3 agents are running.", "Running now", "Running now",
            "Claude Code, “acme-api” · at least 50 min: Connected to 3 addresses. At least 5 addresses",
            "Claude Code, “storefront-web” · at least 22 h 45 min: Connected to 2 addresses. At least 11 addresses",
            "Codex, “infra-scripts” · at least 1 h 57 min: Running. At least 2 addresses",
        ])
        for word in words {
            for claim in ["talking", "Talking", "orking", "dle", "quiet"] {
                #expect(!word.contains(claim), "\(word)")
            }
        }
    }
}
