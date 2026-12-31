// SPDX-License-Identifier: Apache-2.0

import Foundation
import Testing

/// That a click on a row does what the row's button does, read from the sources (docs/engineering/views.md §6.11,
/// §16.2). No click reaches a window that is never shown, so what `RowClickTests` cannot press is held here as code:
/// what a row does with a click, that each row gives it the same action as its button, and that nothing gives a row a
/// second click, a second Tab stop or no click at all. That the code works is for a person to see.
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
                    .onDisappear { isHovered = false }
                    .frameProbe("\(name).click")
            } else {
                content
            }
            """#,
            // The whole of what a row is given, so that nothing is added to it beside the modifier.
            """
            \(declaration)
                modifier(RowClick(name: name, shape: shape, press: press))
            }
            """,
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
        Wiring(what: "an app's row in System does", file: "System/SystemTableView.swift", blocks: [
            "let toggle = toggle(row)",
            #"""
                chevron(row, press: toggle)
            }
            .padding(.horizontal, SystemLayout.panelPaddingAcross)
            .frame(minHeight: SystemLayout.rowHeight)
            .rowClick("table.row.\(index)", shape: .band, press: toggle)
            .topHairline()
            """#,
            """
            guard row.canOpen else { return nil }
            return {
                if open.contains(row.id) {
                    open.remove(row.id)
                } else {
                    open.insert(row.id)
                }
            }
            """,
            """
            if let press {
                let isOpen = open.contains(row.id)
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

    /// All the lines of the interface that have one thing a row could be given by mistake, by their files.
    struct Lines: Sendable, CustomTestStringConvertible {
        let what: String
        let spellings: [String]
        let known: [String: [String]]

        var testDescription: String {
            what
        }
    }

    /// Read in every folder, not in the rows' own alone: a helper in another file reaches a row as well as a line in
    /// the row does, and it is one line more here.
    static let reaching: [Lines] = [
        Lines(what: "a click, or a second one", spellings: ["Gesture", "gesture(", "rowClick(", "RowClick("], known: [
            component: [
                ".onTapGesture(perform: press)", declaration,
                "modifier(RowClick(name: name, shape: shape, press: press))",
            ],
            "Dropdowns/TopUsersSection.swift": [
                #".rowClick("topUsers.row.\(place)", shape: .band, press: toggle)"#,
            ],
            "System/SystemTableView.swift": [
                #".rowClick("table.row.\(index)", shape: .band, press: toggle)"#,
            ],
            "Glance/GlanceActorRowView.swift": [#".rowClick("row.\(place)", press: toggle)"#],
            "Glance/GlanceActorsRegion.swift": [#".rowClick("more", shape: shape, press: openAgents)"#],
            "Glance/GlanceOnlineView.swift": [#".rowClick("online.row", press: toggle)"#],
            "Activity/ActivityTableView.swift": [".onTapGesture { onSelect?() }"],
            "Connections/ConnectionListView.swift": [".onTapGesture(perform: onSelect)"],
            "Settings/MeterRowsList.swift": [
                "@GestureState private var drag: MeterRowDrag?",
                ".gesture(dragging(row, from: place, of: rows.count))",
                "private func dragging(_ row: MeterRow, from place: Int, of count: Int) -> some Gesture {",
                "DragGesture(minimumDistance: Self.dragStart, coordinateSpace: .global)",
            ],
        ]),
        Lines(what: "a Tab stop beside its button's", spellings: ["focusable("], known: [
            "Activity/ActivityTableView.swift": [".focusable(true, interactions: .edit)"],
            "Connections/ConnectionListView.swift": [".focusable(true, interactions: .edit)"],
            "Settings/MeterRowsList.swift": [".focusable(true, interactions: .activate)"],
            "Settings/SettingsQuestionView.swift": [".focusable(false)"],
        ]),
        Lines(what: "no click at all", spellings: ["allowsHitTesting("], known: [
            "Agents/AgentRowView.swift": ["accessibilityHidden(true).allowsHitTesting(!opens)"],
            "Settings/SettingsQuestionView.swift": [".allowsHitTesting(false)"],
            "System/SystemPanelView.swift": [".allowsHitTesting(onOpen == nil)"],
        ]),
    ]

    private static let declaration =
        "func rowClick(_ name: String, shape: RowShape = .row, press: (@MainActor () -> Void)?) -> some View {"

    /// One way to open a row in Glance and System. A line that is new here is read first: it belongs in the list if no
    /// row that opens by a click can have it. A new row that opens is added to `wirings` too, or it has a click that no
    /// test has read.
    @Test(arguments: reaching)
    func `every line that could give a row this is known, in any file`(lines: Lines) throws {
        let files = try Self.everyFile()
        #expect(Set(lines.known.keys).isSubset(of: files))
        for file in files {
            let found = try GlanceWiringSourceTests.code(file).filter { line in
                lines.spellings.contains { line.contains($0) }
            }
            #expect(found == lines.known[file, default: []], "\(file)")
        }
    }

    /// The two other ways to make a row deaf to a click, one of them a helper of the Agents list, in the folders whose
    /// views a row is made of. `GlanceWiringSourceTests` holds the first for Glance and its dropdowns.
    @Test func `nothing a row is made of is disabled`() throws {
        let files = try Self.everyFile().filter { file in
            ["Components/", "Dropdowns/", "Glance/", "Now/", "System/"].contains { file.hasPrefix($0) }
        }
        #expect(files.contains("Now/NowActorsCard.swift") && files.contains(Self.component))
        for file in files {
            let dead = try GlanceWiringSourceTests.code(file).filter { line in
                line.contains("disabled(") || line.contains("agentsCell(")
            }
            #expect(dead.isEmpty, "\(file): \(dead)")
        }
    }

    /// Every source of the interface, by its path in the package's sources.
    private static func everyFile() throws -> [String] {
        let files = try FileManager.default.subpathsOfDirectory(atPath: GlanceWiringSourceTests.folder.path())
            .filter { $0.hasSuffix(".swift") }
        #expect(files.count > 100)
        return files.sorted()
    }

    /// Only a picture names the row to draw as under the pointer. In the app the pointer does.
    @Test func `the app never says which row is under the pointer`() throws {
        let naming = try Self.everyFile().filter { file in
            try GlanceWiringSourceTests.code(file).contains { $0.contains("rowUnderPointer") }
        }
        #expect(Set(naming) == [
            Self.component, "Dropdowns/DropdownPreviews.swift", "Glance/GlanceActorsPreviews.swift",
            "Now/NowPreviews.swift",
        ])
    }
}
