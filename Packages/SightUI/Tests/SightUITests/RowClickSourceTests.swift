// SPDX-License-Identifier: Apache-2.0

import Foundation
import Testing

/// That a click on a row does what the row's button does, read from the sources (docs/engineering/views.md §6.11,
/// §16.2). No click reaches a window that is never shown, so what `RowClickTests` cannot press is held here as code:
/// what a row does with a click, that each row gives it the same action as its button, and that Glance and its
/// dropdowns have no other way to take one. That the code works is for a person to see.
struct RowClickSourceTests {
    private typealias Wiring = GlanceWiringSourceTests.Wiring

    private static let wirings: [GlanceWiringSourceTests.Wiring] = [
        Wiring(what: "a click anywhere in a row does its action, and the pointer tints it", file: component, blocks: [
            #"""
            if let press {
                let isTinted = isHovered || rowUnderPointer == name
                let shape = UnevenRoundedRectangle(cornerRadii: shape.corners, style: .continuous)
                content
                    .environment(\.isOnTint, isTinted)
                    .background(isTinted ? SightColor.surface3 : .clear, in: shape)
                    .contentShape(shape)
                    .onTapGesture(perform: press)
                    .onHover { isHovered = $0 }
                    .frameProbe("\(name).click")
            } else {
                content
            }
            """#,
        ]),
        Wiring(what: "an agent's row opens as its button does", file: "Glance/GlanceActorRowView.swift", blocks: [
            "let toggle = actions.toggle(row)",
            #"""
                    press: toggle
                )
                .frameProbe("row.\(place).button")
            }
            """#,
            #"""
            .rowClick("row.\(place)", press: toggle)
            .frameProbe("row.\(place)")
            if let places {
            """#,
        ]),
        Wiring(what: "the line for what else is online does", file: "Glance/GlanceOnlineView.swift", blocks: [
            """
            GlanceDisclosureButton(isOpen: isOpen, words: GlanceSpoken.online(isOpen: isOpen), press: toggle)
            """,
            """
            .rowClick("online.row", press: toggle)
            .frameProbe("online.row")
            if isOpen {
            """,
        ]),
        Wiring(what: "the line for the rest opens Agents", file: "Glance/GlanceActorsRegion.swift", blocks: [
            "Button(action: openAgents) {",
            """
            .rowClick("more", shape: shape, press: openAgents)
            .frameProbe("more")
            """,
        ]),
        Wiring(what: "an app's row in a dropdown does", file: "Dropdowns/TopUsersSection.swift", blocks: [
            "let toggle = toggle(item)",
            #"""
                openButton(isOpen: open.contains(item.id), name: name, press: toggle)
            }
            .rowClick("topUsers.row.\(place)", shape: .band, press: toggle)
            """#,
            """
            guard item.canOpen else { return nil }
            return {
                if open.contains(item.id) {
                    open.remove(item.id)
                } else {
                    open.insert(item.id)
                }
            }
            """,
            """
            if let press {
                Button(action: press) {
            """,
        ]),
    ]

    private static let component = "Components/RowClick.swift"

    @Test(arguments: wirings)
    func `each row that opens does so by its button and by a click`(wiring: GlanceWiringSourceTests.Wiring) throws {
        let code = try GlanceWiringSourceTests.code(wiring.file)
        for block in wiring.blocks {
            #expect(
                GlanceWiringSourceTests.count(block, in: code) == 1,
                "\(wiring.file) no longer has, once and whole:\n\(block)"
            )
        }
    }

    /// One way to open a row in all of Glance. A fifth row that opens is added above too, or it has a click that no
    /// test has read.
    @Test func `the rows of Glance and its dropdowns take a click in one way`() throws {
        let sources = try GlanceWiringSourceTests.everySource()
        let clicks = sources.flatMap { source in
            source.code.filter { $0.contains(".rowClick(") }.map { "\(source.file): \($0)" }
        }
        #expect(clicks.sorted() == [
            #"Dropdowns/TopUsersSection.swift: .rowClick("topUsers.row.\(place)", shape: .band, press: toggle)"#,
            #"Glance/GlanceActorRowView.swift: .rowClick("row.\(place)", press: toggle)"#,
            #"Glance/GlanceActorsRegion.swift: .rowClick("more", shape: shape, press: openAgents)"#,
            #"Glance/GlanceOnlineView.swift: .rowClick("online.row", press: toggle)"#,
        ])
        let gestures = ["onTapGesture", "Gesture(", ".gesture(", "Gesture {", "onLongPress", "RowClick("]
        for source in sources {
            let own = source.code.filter { line in gestures.contains { line.contains($0) } }
            #expect(own.isEmpty, "\(source.file): \(own)")
        }
    }

    /// Only a picture names the row to draw as under the pointer. In the app the pointer does.
    @Test func `the app never says which row is under the pointer`() throws {
        let files = try FileManager.default.subpathsOfDirectory(atPath: GlanceWiringSourceTests.folder.path())
            .filter { $0.hasSuffix(".swift") }
        #expect(files.count > 100)
        let naming = try files.filter { file in
            try GlanceWiringSourceTests.code(file).contains { $0.contains("rowUnderPointer") }
        }
        #expect(Set(naming) == [
            Self.component, "Dropdowns/DropdownPreviews.swift", "Glance/GlanceActorsPreviews.swift",
            "Now/NowPreviews.swift",
        ])
    }
}
