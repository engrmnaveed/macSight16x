// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightUI
import SwiftUI
import Testing

/// What only the sources can show of Settings' views (docs/engineering/views.md §17.5): how the notices are opened,
/// which happens in a window with a sheet, and who leaves the system's controls out.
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
