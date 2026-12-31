// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightExplain
import Testing

struct VitalsNameTests {
    @Test func `only names that read as macOS get marked on the process lists`() {
        for name in ["macOS", "mac\u{200B}OS", "mac\u{202E}OS"] {
            #expect(SentenceName.vitalsName(ObservedString(name)) == ObservedString("A program named macOS"))
        }
        for name in ["You", "Example", "Sight", "macOSHelper", ""] {
            #expect(SentenceName.vitalsName(ObservedString(name)) == ObservedString(name))
        }
    }
}
