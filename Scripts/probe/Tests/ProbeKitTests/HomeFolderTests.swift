// SPDX-License-Identifier: Apache-2.0

@testable import ProbeKit
import Testing

struct HomeFolderTests {
    private let home = HomeFolder(["/Users/example"])

    private static let cases: [(path: String, shown: String)] = [
        ("/Users/example/.example/bin/agent", "~/.example/bin/agent"),
        ("/Users/example", "~"),
        ("/Users/example/", "~/"),
        // Not at a folder boundary: another account whose name starts the same way.
        ("/Users/example2/bin/agent", "/Users/example2/bin/agent"),
        ("/Users/examplesuffix", "/Users/examplesuffix"),
        // Only the start of a path is replaced.
        ("/opt/Users/example/bin", "/opt/Users/example/bin"),
        ("/opt/example/bin/agent", "/opt/example/bin/agent"),
        // Case is exact.
        ("/users/example/bin", "/users/example/bin"),
        ("", ""),
        ("relative/Users/example", "relative/Users/example"),
    ]

    @Test(arguments: cases)
    func `the home folder is replaced at the start of a path, at a folder boundary`(path: String, shown: String) {
        #expect(home.shortened(path) == shown)
    }

    @Test func `a trailing slash on the folder makes no difference`() {
        #expect(HomeFolder(["/Users/example/"]).shortened("/Users/example/bin") == "~/bin")
        #expect(HomeFolder(["/Users/example//"]).shortened("/Users/example/bin") == "~/bin")
    }

    @Test func `a second name for the folder is replaced too, and the longer one wins`() {
        let both = HomeFolder(["/Users/example", "/System/Volumes/Data/Users/example"])
        #expect(both.shortened("/System/Volumes/Data/Users/example/bin") == "~/bin")
        #expect(both.shortened("/Users/example/bin") == "~/bin")
        let nested = HomeFolder(["/Users", "/Users/example"])
        #expect(nested.shortened("/Users/example/bin") == "~/bin")
    }

    @Test func `a folder that is not an absolute path, or is the root, replaces nothing`() {
        for folder in ["", "/", "//", "Users/example", "~", " "] {
            let ignored = HomeFolder([folder])
            #expect(ignored.shortened("/Users/example/bin") == "/Users/example/bin", "folder \(folder)")
            #expect(ignored.shortened("/bin/sh") == "/bin/sh", "folder \(folder)")
        }
    }

    @Test func `no folder at all replaces nothing`() {
        #expect(HomeFolder([]).shortened("/Users/example/bin") == "/Users/example/bin")
    }

    @Test func `non-ASCII text after the home folder is kept as it is`() {
        #expect(home.shortened("/Users/example/caf\u{E9}/\u{1F680}") == "~/caf\u{E9}/\u{1F680}")
    }
}
