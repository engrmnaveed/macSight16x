// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightActorsSessions
import SightCore
import Testing

// Rule 3 (decision #60 d), the part that says which working directories are projects: `/`, the home folder itself and
// folders macOS owns are not. A path that cannot name a folder identifies nothing and is not known. The identity of a
// project is the exact bytes of its path. Nothing is read from disk: the paths are text, and the rule only compares it.

@Suite("Which working directories are projects")
struct ProjectRuleTests {
    @Test(arguments: [
        "/Users/example/dev/acme-api",
        "/Users/example/dev/acme-api/packages/server",
        "/Users/example/Desktop/acme-api",
        "/Users/example/Documents/acme-api",
        "/Users/example/Applications-old/acme-api",
        "/Users/exampleX/dev/acme-api",
        "/Users/Shared/acme-api",
        "/Volumes/Work/acme-api",
        "/opt/example/acme-api",
        "/Users/example/.config/acme",
        "/Users/example/dev/ac me",
        "/Users/example/dev/ünïcode-项目",
    ])
    func `a folder that is not one of the excluded ones is a project`(path: String) {
        guard case .project = ProjectFixture.finding(path) else {
            Issue.record("Expected a project for a path the test gave.")
            return
        }
    }

    @Test func `the root folder is not a project`() {
        #expect(ProjectFixture.finding("/") == .noProject(.root))
    }

    @Test func `the home folder itself is not a project, but what is inside it is`() {
        #expect(ProjectFixture.finding("/Users/example") == .noProject(.home))
        #expect(ProjectFixture.finding("/Users/example/dev").folder != nil)
    }

    @Test func `the home folder is recognized wherever it is, with letter case folded`() throws {
        let rule = try #require(ProjectRule(home: "/opt/people/Ada"))

        #expect(rule.finding(for: ProjectFixture.observed("/opt/people/Ada")) == .noProject(.home))
        #expect(rule.finding(for: ProjectFixture.observed("/opt/people/ada")) == .noProject(.home))
        #expect(rule.finding(for: ProjectFixture.observed("/OPT/People/ADA")) == .noProject(.home))
        #expect(rule.finding(for: ProjectFixture.observed("/opt/people/Ada2")).folder != nil)
        #expect(rule.finding(for: ProjectFixture.observed("/opt/people")).folder != nil)
    }

    @Test(arguments: [
        // What macOS keeps at the top of the disk, and everything under it.
        "/System", "/System/Library/Frameworks", "/System/Volumes/Data/Users/example/dev/acme-api",
        "/usr", "/usr/local/bin", "/bin", "/sbin", "/sbin/mount", "/Library", "/Library/Application Support/Example",
        "/Applications", "/Applications/Example.app/Contents/MacOS", "/private", "/private/tmp/scratch",
        "/private/var/folders/aa/bbbb/T", "/var", "/var/root", "/etc", "/dev", "/cores", "/tmp", "/tmp/scratch",
        // The places accounts and disks are kept, but not what a person puts inside them.
        "/Users", "/Users/Shared", "/Volumes", "/Volumes/Work",
        // What macOS makes inside an account's home folder.
        "/Users/example/Library", "/Users/example/Library/Application Support/Example",
        "/Users/example/Applications", "/Users/example/Applications/Example.app",
        "/Users/example/Desktop", "/Users/example/Documents", "/Users/example/Downloads", "/Users/example/Movies",
        "/Users/example/Music", "/Users/example/Pictures", "/Users/example/Public",
    ])
    func `a folder macOS owns is not a project`(path: String) {
        #expect(ProjectFixture.finding(path) == .noProject(.ownedByMacOS))
    }

    @Test(arguments: [
        // Not a path to a folder.
        "", "acme-api", "dev/acme-api", "./acme-api", "~/dev/acme-api",
        // Empty, `.` and `..` components can make two spellings of one folder, so no spelling is trusted.
        "//", "/Users//example", "/Users/example/", "/Users/example/dev/", "/Users/example/./dev",
        "/Users/example/dev/..", "/Users/example/../example/dev/acme-api", "/..", "/.",
        // A NUL ends a C string: a name with one is not what the system holds.
        "/Users/example/dev/acme\u{0}-api",
    ])
    func `a path that cannot name a folder is not known`(path: String) {
        #expect(ProjectFixture.finding(path) == .notKnown(.notReported))
    }

    @Test func `a path that was cut identifies nothing and is not known`() {
        let long = "/Users/example/dev/" + String(repeating: "a", count: ObservedString.byteLimit)
        let observed = ObservedString(long)

        #expect(observed.isTruncated)
        #expect(ProjectFixture.rule.finding(for: .known(observed)) == .notKnown(.notReported))
    }

    @Test func `a path of the longest length that is kept is a project`() {
        let path = "/Users/example/" + String(repeating: "a", count: ObservedString.byteLimit - 15)
        let observed = ObservedString(path)

        #expect(!observed.isTruncated)
        #expect(ProjectFixture.rule.finding(for: .known(observed)).folder != nil)
    }

    @Test(arguments: UnknownReason.allCases)
    func `a working directory the provider did not give says why`(reason: UnknownReason) {
        #expect(ProjectFixture.rule.finding(for: .unknown(reason)) == .notKnown(reason))
    }

    // The identity of a project is its exact path.

    @Test func `two paths of the same bytes are one project`() throws {
        let first = try ProjectFixture.folder("/Users/example/dev/acme-api")
        let second = try ProjectFixture.folder("/Users/example/dev/acme-api")

        #expect(first == second)
        #expect(Set([first, second]).count == 1)
    }

    @Test(arguments: [
        ("/Users/example/dev/acme-api", "/Users/example/dev/Acme-api"),
        ("/Users/example/dev/acme-api", "/Users/example/dev/acme-api2"),
        ("/Users/example/dev/acme-api", "/Users/example/other/acme-api"),
        // Written two ways in Unicode and drawn the same: still two paths, since the identity is the bytes.
        ("/Users/example/dev/caf\u{E9}", "/Users/example/dev/cafe\u{301}"),
        // A zero-width character makes another folder that reads the same: naming is what keeps the two apart.
        ("/Users/example/dev/acme-api", "/Users/example/dev/acme\u{200B}-api"),
    ])
    func `paths that differ in any byte are two projects`(first: String, second: String) throws {
        let one = try ProjectFixture.folder(first)
        let other = try ProjectFixture.folder(second)

        #expect(one != other)
        #expect(Set([one, other]).count == 2)
    }

    @Test func `a project keeps the path it was made from`() throws {
        let folder = try ProjectFixture.folder("/Users/example/dev/acme-api")

        #expect(folder.path.untrusted == "/Users/example/dev/acme-api")
        #expect(!folder.path.isTruncated)
    }

    // The home folder the rule is made with.

    @Test(arguments: [
        "",
        "/",
        "Users/example",
        "/Users//example",
        "/Users/example/.",
        "/Users/../example",
        "/a\u{0}b",
        "//",
    ])
    func `a home folder that is not a clean absolute path makes no rule`(home: String) {
        #expect(ProjectRule(home: home) == nil)
    }

    @Test func `one trailing slash on the home folder is ignored`() throws {
        let rule = try #require(ProjectRule(home: "/Users/example/"))

        #expect(rule == ProjectFixture.rule)
    }

    @Test(arguments: ["/Users/example//", "/Users/example///"])
    func `more than one trailing slash on the home folder makes no rule`(home: String) {
        #expect(ProjectRule(home: home) == nil)
    }
}
