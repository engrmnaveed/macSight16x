// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightUI
import SwiftUI
import Testing

/// What only the sources can show of Settings' views (docs/engineering/views.md §17.5, §17.7): how the notices are
/// opened, which happens in a window with a sheet, what a hand on the meter's rows does, and who leaves the system's
/// controls out.
struct SettingsSourceTests {
    /// The address itself is held to the one in `SECURITY.md` (`SightProductTests`).
    @Test func `the link to the source leads to Sight's own repository`() throws {
        let code = try GlanceWiringSourceTests.code("Settings/GeneralSettingsView.swift")
        let link = """
        if let source = URL(string: SightProduct.repository) {
            Link(destination: source) {
                Text(verbatim: SettingsText.viewSource)
        """
        #expect(GlanceWiringSourceTests.count(link, in: code) == 1)
        #expect(code.count { $0.contains("Link(") } == 1)
    }

    @Test func `the licenses' button opens the sheet, and Done closes it`() throws {
        let code = try GlanceWiringSourceTests.code("Settings/GeneralSettingsView.swift")
        for block in [
            """
            Button(SettingsText.viewLicenses) { showsNotices = true }
                .buttonStyle(.sightPlain)
            """,
            """
            .sheet(isPresented: $showsNotices) {
                if let notices {
                    NoticesView(notices) { showsNotices = false }
                }
            }
            """,
        ] {
            #expect(GlanceWiringSourceTests.count(block, in: code) == 1, "once and whole:\n\(block)")
        }
    }

    /// No test drags, types or opens a menu in a window. So this holds that each way to move a row of the meter is
    /// there, and moves it the way it says: where a move leads is `MeterArrangementTests`' and `MeterRowDragTests`',
    /// and VoiceOver's actions are used in `MenuBarSettingsAccessibilityTests`. The arrow keys reach a row only while
    /// it can take the keyboard's focus, which macOS gives it with Keyboard navigation on: a setting of the Mac's.
    @Test func `a drag, the arrow keys and the row's menu each move the row their way`() throws {
        let code = try GlanceWiringSourceTests.code("Settings/MeterRowsList.swift")
        for block in [
            ".gesture(dragging(row, from: place, of: rows.count))",
            """
            .onEnded { value in
                let drag = MeterRowDrag(from: place, count: count, distance: value.translation.height)
                arrangement.move(row, to: drag.place)
            }
            """,
            """
            .focusable(true, interactions: .activate)
            .onKeyPress(.upArrow) { move(.higher) }
            .onKeyPress(.downArrow) { move(.lower) }
            """,
            """
            .contextMenu {
                ForEach(MeterArrangement.Step.allCases, id: \\.self) { step in
                    Button(SettingsText.move(step)) { move(step) }
                        .disabled(!arrangement.canMove(row, step))
                }
            }
            """,
            """
            guard arrangement.canMove(row, step) else { return .ignored }
            arrangement.move(row, step)
            return .handled
            """,
        ] {
            #expect(GlanceWiringSourceTests.count(block, in: code) == 1, "once and whole:\n\(block)")
        }
    }

    /// A window has the system's switch: only an image is drawn without it, and one place says so.
    @Test func `the system's controls are drawn unless an image is`() throws {
        #expect(EnvironmentValues().drawsSystemControls)
        let folder = GlanceWiringSourceTests.folder
        let files = try FileManager.default.subpathsOfDirectory(atPath: folder.path).filter { $0.hasSuffix(".swift") }
        let setters = try files.filter { file in
            try GlanceWiringSourceTests.code(file).contains { $0.contains(#".environment(\.drawsSystemControls"#) }
        }
        #expect(setters == ["Components/FixedRendering.swift"])
    }
}
