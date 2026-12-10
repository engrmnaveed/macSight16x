// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightExplain
import Testing

/// The About panel's menu item and its build field. The commit and the flag come from the app's Info.plist, which
/// anyone can edit, so what is recorded there is shown only when it has the exact shape a build records.
struct AboutTextTests {
    private static let fullHash = "0123456789abcdef0123456789abcdef01234567"

    @Test func `the menu item names the product from its constant`() {
        #expect(AboutText.menuItem == "About \(SightProduct.name)")
        #expect(AboutText.menuItem.hasPrefix("About "))
        #expect(AboutText.menuItem.hasSuffix(SightProduct.name))
    }

    // MARK: - What is shown

    @Test func `a recorded short commit follows the build number`() {
        #expect(AboutText
            .buildField(buildNumber: "1", recordedCommit: "1371ed8", recordedModified: nil) == "1, 1371ed8")
    }

    @Test func `a full length commit is shown whole`() {
        let text = AboutText.buildField(buildNumber: "1", recordedCommit: Self.fullHash, recordedModified: "")
        #expect(text == "1, \(Self.fullHash)")
    }

    @Test func `a commit of digits only is a commit`() {
        #expect(AboutText
            .buildField(buildNumber: "1", recordedCommit: "1234567", recordedModified: nil) == "1, 1234567")
    }

    @Test func `local changes are added after the commit`() {
        let text = AboutText.buildField(buildNumber: "1", recordedCommit: "1371ed8", recordedModified: "1")
        #expect(text == "1, 1371ed8, with local changes")
    }

    // MARK: - What counts as not recorded

    /// Each of these is a commit text that is not 7 to 40 characters of 0-9 and a-f: no override at all.
    @Test(arguments: [
        "",
        "1371ed",
        "1371ED8",
        "1371eD8",
        "1371ed8a1371ed8a1371ed8a1371ed8a1371ed8a1",
        " 1371ed8",
        "1371ed8 ",
        "1371 ed8",
        "1371ed8\n",
        "\n1371ed8",
        "1371ed8\r\n",
        "1371ed8\t",
        "1371ed8\u{202E}",
        "\u{202E}1371ed8",
        "1371\u{202E}ed8",
        "1371ed8\u{200B}",
        "1371ed8\u{0}",
        "1371ed8\u{7F}",
        "1371ed8\u{301}",
        "g371ed8",
        "1371ed8-dirty",
        "$(SIGHT_BUILD_COMMIT)",
        "${SIGHT_BUILD_COMMIT}",
        "\u{FF11}\u{FF13}\u{FF17}\u{FF11}\u{FF45}\u{FF44}\u{FF18}",
        "HEAD",
    ])
    func `a commit text of the wrong shape counts as not recorded`(text: String) {
        #expect(AboutText.buildField(buildNumber: "1", recordedCommit: text, recordedModified: nil) == nil)
        // The flag does not bring a commit back.
        #expect(AboutText.buildField(buildNumber: "1", recordedCommit: text, recordedModified: "1") == nil)
    }

    @Test func `no commit at all is not recorded`() {
        #expect(AboutText.buildField(buildNumber: "1", recordedCommit: nil, recordedModified: nil) == nil)
        #expect(AboutText.buildField(buildNumber: "1", recordedCommit: nil, recordedModified: "1") == nil)
        #expect(AboutText.buildField(buildNumber: nil, recordedCommit: nil, recordedModified: nil) == nil)
    }

    @Test func `the shortest and longest accepted commits are 7 and 40 characters`() {
        #expect(AboutText
            .buildField(buildNumber: "1", recordedCommit: "abcdef0", recordedModified: nil) == "1, abcdef0")
        let forty = String(repeating: "f", count: 40)
        #expect(AboutText.buildField(buildNumber: "1", recordedCommit: forty, recordedModified: nil) == "1, \(forty)")
        #expect(AboutText.buildField(buildNumber: "1", recordedCommit: "abcdef", recordedModified: nil) == nil)
        #expect(AboutText.buildField(buildNumber: "1", recordedCommit: forty + "f", recordedModified: nil) == nil)
    }

    // MARK: - The modified flag

    /// Only the text `1` counts, and only beside a commit.
    @Test(arguments: [
        "0", "true", "TRUE", "yes", "", " 1", "1 ", "1\n", "11", "01", "\u{FF11}", "\u{202E}1",
        "$(SIGHT_BUILD_MODIFIED)",
    ])
    func `a flag other than 1 adds nothing`(flag: String) {
        let text = AboutText.buildField(buildNumber: "1", recordedCommit: "1371ed8", recordedModified: flag)
        #expect(text == "1, 1371ed8")
    }

    @Test func `a missing flag adds nothing`() {
        #expect(AboutText
            .buildField(buildNumber: "1", recordedCommit: "1371ed8", recordedModified: nil) == "1, 1371ed8")
    }

    // MARK: - The build number

    @Test func `a build number of digits and points is shown as it is`() {
        #expect(AboutText
            .buildField(buildNumber: "42", recordedCommit: "1371ed8", recordedModified: nil) == "42, 1371ed8")
        #expect(AboutText.buildField(buildNumber: "1.2.3", recordedCommit: "1371ed8", recordedModified: "1")
            == "1.2.3, 1371ed8, with local changes")
    }

    /// The build number is read from the same file, so it gets the same care: a value of another shape is left out and
    /// the commit still shows.
    @Test(arguments: [
        "", " ", "1\u{202E}", "abc", "1\n", "$(CURRENT_PROJECT_VERSION)", "\u{FF11}", "1 2", String(
            repeating: "1",
            count: 33
        ),
    ])
    func `a build number of another shape is left out`(buildNumber: String) {
        let text = AboutText.buildField(buildNumber: buildNumber, recordedCommit: "1371ed8", recordedModified: nil)
        #expect(text == "1371ed8")
    }

    @Test func `a missing build number is left out`() {
        #expect(AboutText.buildField(buildNumber: nil, recordedCommit: "1371ed8", recordedModified: nil) == "1371ed8")
        #expect(AboutText.buildField(buildNumber: nil, recordedCommit: "1371ed8", recordedModified: "1")
            == "1371ed8, with local changes")
    }
}
