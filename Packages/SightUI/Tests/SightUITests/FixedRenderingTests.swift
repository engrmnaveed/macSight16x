// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightUI
import Testing

/// That previews and frame checks draw the same letters whatever languages the Mac has (docs/engineering/views.md
/// §5.1).
struct FixedRenderingTests {
    /// Only a Mac with Arabic as its first language sets letters elsewhere when nothing fixes this, and no language set
    /// around a view does the same on another Mac. So what is drawn cannot show that the line is there: the source can.
    @Test func `the language letters are set in is fixed, in one place`() throws {
        let folder = GlanceWiringSourceTests.folder
        let files = try FileManager.default.subpathsOfDirectory(atPath: folder.path).filter { $0.hasSuffix(".swift") }
        let setting = try files.filter { file in
            try GlanceWiringSourceTests.code(file).contains { $0.contains(".typesettingLanguage(") }
        }
        #expect(setting == ["Components/FixedRendering.swift"])
    }
}
