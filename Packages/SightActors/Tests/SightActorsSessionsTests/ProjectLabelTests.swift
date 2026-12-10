// SPDX-License-Identifier: Apache-2.0

@testable import SightActorsSessions
import SightCore
import Testing

// Rule 3 (decision #60 d), review ruling G6: names collide as read, which also folds white space, and when the one
// parent
// added would be a home folder the label says so with a case of its own, so a screen uses its own word and the
// account's
// name is not shown.

@Suite("What a label says when names collide")
struct ProjectLabelTests {
    private func labels(_ paths: [String]) throws -> [String: ProjectLabel] {
        let folders = try paths.map(ProjectFixture.folder)
        let named = ProjectNaming.labels(for: folders)
        return try Dictionary(
            uniqueKeysWithValues: zip(paths, folders).map { path, folder in
                try (path, #require(named[folder]))
            }
        )
    }

    @Test(arguments: [
        // Runs, leading and trailing white space.
        ("/Users/example/dev/acme  api", "/Users/example/other/acme api"),
        ("/Users/example/dev/ acme api", "/Users/example/other/acme api"),
        ("/Users/example/dev/acme api ", "/Users/example/other/acme api"),
        ("/Users/example/dev/  acme   api  ", "/Users/example/other/acme api"),
        // A no-break space, a tab, an ideographic space and a mix, with letter case.
        ("/Users/example/dev/acme\u{00A0}api", "/Users/example/other/acme api"),
        ("/Users/example/dev/acme\tapi", "/Users/example/other/acme api"),
        ("/Users/example/dev/acme\u{3000}api", "/Users/example/other/acme api"),
        ("/Users/example/dev/ACME\u{00A0} \u{2003}Api", "/Users/example/other/acme api"),
    ])
    func `names that differ only in white space collide`(first: String, second: String) throws {
        let named = try labels([first, second])

        #expect(try #require(named[first]).parent == .named("dev"))
        #expect(try #require(named[second]).parent == .named("other"))
    }

    @Test func `white space between words is not the same as none`() throws {
        let named = try labels(["/Users/example/dev/acme api", "/Users/example/other/acmeapi"])

        #expect(try #require(named["/Users/example/dev/acme api"]).parent == nil)
        #expect(try #require(named["/Users/example/other/acmeapi"]).parent == nil)
    }

    // A parent that is a home folder.

    @Test func `a project directly in the home folder is shown with the home folder as its parent`() throws {
        let named = try labels(["/Users/example/acme-api", "/Users/example/dev/acme-api"])

        #expect(named["/Users/example/acme-api"] == ProjectLabel(name: "acme-api", parent: .homeFolder))
        #expect(named["/Users/example/dev/acme-api"] == ProjectLabel(name: "acme-api", parent: .named("dev")))
    }

    @Test(arguments: ["/Users/other/acme-api", "/USERS/EXAMPLE/acme-api"])
    func `another account's home folder, and any letter case of ours, is the home folder too`(path: String) throws {
        let named = try labels([path, "/Users/example/dev/acme-api"])

        #expect(try #require(named[path]).parent == .homeFolder)
    }

    @Test func `the person's own home folder away from Users is the home folder`() throws {
        let rule = try #require(ProjectRule(home: "/opt/people/Ada"))
        let inHome = try #require(rule.finding(for: ProjectFixture.observed("/opt/people/Ada/acme-api")).folder)
        let elsewhere = try ProjectFixture.folder("/Users/example/dev/acme-api")

        let named = ProjectNaming.labels(for: [inHome, elsewhere])

        #expect(named[inHome]?.parent == .homeFolder)
        #expect(inHome.parent == .homeFolder)
    }

    @Test func `no account name is in a label whose parent is a home folder`() throws {
        let one = try ProjectFixture.folder("/Users/example/acme-api")
        let other = try ProjectFixture.folder("/Users/someone-else/acme-api")
        let named = ProjectNaming.labels(for: [one, other])

        // They collide, both parents are the home folder, and so the two labels are alike: the account is not told.
        #expect(named[one] == named[other])
        #expect(named[one]?.parent == .homeFolder)
        for text in ProjectFixture.representations(of: named) + [named[one]?.name ?? ""] {
            #expect(!text.contains("example") && !text.contains("someone"))
        }
    }

    @Test func `the home folder is the parent only when the names collide`() throws {
        let named = try labels(["/Users/example/acme-api", "/Users/example/dev/storefront-web"])

        #expect(named["/Users/example/acme-api"] == ProjectLabel(name: "acme-api", parent: nil))
    }

    @Test func `a folder in the shared folder has the shared folder's name as its parent, which is no account's`(
    ) throws {
        let folder = try ProjectFixture.folder("/Users/Shared/acme-api")

        #expect(folder.parent == .named("Shared"))
    }

    @Test func `a folder under a folder named like a home folder, but deeper, has that folder's name`() throws {
        let folder = try ProjectFixture.folder("/Users/example/dev/Users/acme-api")

        #expect(folder.parent == .named("Users"))
    }

    @Test func `the parent of a project directly under the root is none, and under a hidden name is none`() throws {
        #expect(try ProjectFixture.folder("/acme-api").parent == nil)
        #expect(try ProjectFixture.folder("/Users/example/dev/acme-api").parent == .named("dev"))
        #expect(try ProjectFixture.folder("/Users/example/\u{200B}/acme-api").parent == nil)
    }

    @Test func `a parent prints no name`() throws {
        let parent = try #require(ProjectFixture.folder("/Users/example/canary-q7z/acme-api").parent)

        for text in ProjectFixture.representations(of: parent) {
            #expect(!text.contains("canary"))
        }
        for text in ProjectFixture.representations(of: ProjectParent.homeFolder) {
            #expect(!text.contains("example"))
        }
    }
}
