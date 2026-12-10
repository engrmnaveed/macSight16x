// SPDX-License-Identifier: Apache-2.0

@testable import SightActorsSessions
import SightCore
import Testing

// Rule 3 (decision #60 d), the part about what a person sees of a path: the folder's name alone, through the display
// function for observed names, with one parent folder added only when two projects' names collide. Never the full path.

@Suite("What a person sees of a project")
struct ProjectNamingTests {
    private func labels(_ paths: [String]) throws -> [String: ProjectLabel] {
        let folders = try paths.map(ProjectFixture.folder)
        let named = ProjectNaming.labels(for: folders)
        return try Dictionary(
            uniqueKeysWithValues: zip(paths, folders).map { path, folder in
                try (path, #require(named[folder]))
            }
        )
    }

    @Test func `a project that shares its name with no other is shown by its name alone`() throws {
        let named = try labels(["/Users/example/dev/acme-api"])

        #expect(named["/Users/example/dev/acme-api"] == ProjectLabel(name: "acme-api", parent: nil))
    }

    @Test func `projects with different names are shown by their names alone`() throws {
        let named = try labels(["/Users/example/dev/acme-api", "/Users/example/dev/storefront-web"])

        #expect(named["/Users/example/dev/acme-api"] == ProjectLabel(name: "acme-api", parent: nil))
        #expect(named["/Users/example/dev/storefront-web"] == ProjectLabel(name: "storefront-web", parent: nil))
    }

    @Test func `two projects with one name are each shown with one parent folder`() throws {
        let named = try labels(["/Users/example/dev/acme-api", "/opt/example/tmp-copies/acme-api"])

        #expect(named["/Users/example/dev/acme-api"] == ProjectLabel(name: "acme-api", parent: .named("dev")))
        #expect(named["/opt/example/tmp-copies/acme-api"] == ProjectLabel(
            name: "acme-api",
            parent: .named("tmp-copies")
        ))
    }

    @Test func `only one parent is added, and the rest of the path is never shown`() throws {
        let named = try labels(["/Users/example/dev/work/acme-api", "/opt/example/copies/acme-api"])
        let label = try #require(named["/Users/example/dev/work/acme-api"])

        #expect(label.parent == .named("work"))
        #expect(label.name == "acme-api")
        #expect(label.name?.contains("/") == false)
    }

    @Test(arguments: [
        // The same name in another letter case.
        ("/Users/example/dev/Acme-API", "/Users/example/other/acme-api"),
        // The same name once the characters that draw nothing are taken out, as a person would read it.
        ("/Users/example/dev/acme\u{200B}-api", "/Users/example/other/acme-api"),
        ("/Users/example/dev/acme-api\u{202E}", "/Users/example/other/acme-api"),
        // A line break reads as a space.
        ("/Users/example/dev/acme\napi", "/Users/example/other/acme api"),
    ])
    func `names that read the same collide, whatever the bytes`(first: String, second: String) throws {
        let named = try labels([first, second])

        #expect(try #require(named[first]).parent == .named("dev"))
        #expect(try #require(named[second]).parent == .named("other"))
    }

    @Test func `names that differ in more than letter case do not collide`() throws {
        let named = try labels(["/Users/example/dev/acme-api", "/Users/example/other/acme_api"])

        #expect(try #require(named["/Users/example/dev/acme-api"]).parent == nil)
        #expect(try #require(named["/Users/example/other/acme_api"]).parent == nil)
    }

    @Test func `three projects of one name each show a parent, and two that share it stay alike`() throws {
        let paths = ["/Users/example/dev/acme-api", "/Users/example/other/acme-api", "/opt/example/dev/acme-api"]
        let named = try labels(paths)

        #expect(named[paths[0]] == ProjectLabel(name: "acme-api", parent: .named("dev")))
        #expect(named[paths[1]] == ProjectLabel(name: "acme-api", parent: .named("other")))
        // One parent is all that is added: these two are still told apart only by the person's other facts.
        #expect(named[paths[2]] == named[paths[0]])
    }

    @Test func `a project of a name nobody else has is not given a parent because another pair collides`() throws {
        let named = try labels([
            "/Users/example/dev/acme-api", "/Users/example/other/acme-api", "/Users/example/dev/storefront-web",
        ])

        #expect(try #require(named["/Users/example/dev/storefront-web"]).parent == nil)
    }

    @Test func `the same folder given twice is one project and does not collide with itself`() throws {
        let folder = try ProjectFixture.folder("/Users/example/dev/acme-api")
        let named = ProjectNaming.labels(for: [folder, folder])

        #expect(named.count == 1)
        #expect(named[folder] == ProjectLabel(name: "acme-api", parent: nil))
    }

    @Test func `a project that was the other half of a collision loses its parent when the other is gone`() throws {
        let first = try ProjectFixture.folder("/Users/example/dev/acme-api")
        let second = try ProjectFixture.folder("/Users/example/other/acme-api")

        #expect(ProjectNaming.labels(for: [first, second])[first]?.parent == .named("dev"))
        #expect(ProjectNaming.labels(for: [first])[first]?.parent == nil)
    }

    @Test func `the order the projects are given in does not matter`() throws {
        let paths = ["/Users/example/dev/acme-api", "/Users/example/other/acme-api", "/Users/example/dev/web"]
        let folders = try paths.map(ProjectFixture.folder)

        #expect(ProjectNaming.labels(for: folders) == ProjectNaming.labels(for: folders.reversed()))
    }

    @Test func `a project directly under the root has no parent to show`() throws {
        let named = try labels(["/acme-api", "/opt/example/acme-api"])

        #expect(named["/acme-api"] == ProjectLabel(name: "acme-api", parent: nil))
        #expect(named["/opt/example/acme-api"] == ProjectLabel(name: "acme-api", parent: .named("example")))
    }

    @Test func `control and direction characters in a name are taken out before it is shown`() throws {
        let named = try labels(["/Users/example/dev/ac\u{1B}[31mme\u{7}\u{202E}-api"])

        #expect(named.values.first?.name == "ac[31mme-api")
    }

    @Test func `a name that draws nothing has no name to show, and says so rather than showing blank`() throws {
        let named = try labels(["/Users/example/dev/\u{200B}\u{3164}", "/Users/example/other/ \u{2800}"])

        #expect(named["/Users/example/dev/\u{200B}\u{3164}"] == ProjectLabel(name: nil, parent: .named("dev")))
        #expect(named["/Users/example/other/ \u{2800}"] == ProjectLabel(name: nil, parent: .named("other")))
    }

    @Test func `a parent that draws nothing has no parent to show`() throws {
        let named = try labels(["/Users/example/\u{200B}/acme-api", "/Users/example/other/acme-api"])

        #expect(named["/Users/example/\u{200B}/acme-api"] == ProjectLabel(name: "acme-api", parent: nil))
    }

    @Test func `a name of the longest size is shown whole, without taking the label apart`() throws {
        let long = String(repeating: "n", count: ObservedString.byteLimit - 4)
        let folder = try ProjectFixture.folder("/" + long)

        #expect(folder.name?.utf8.count == ObservedString.byteLimit - 4)
        #expect(ProjectNaming.labels(for: [folder])[folder]?.name == long)
    }

    @Test func `a folder knows its name and its parent's, for display only`() throws {
        let folder = try ProjectFixture.folder("/Users/example/dev/acme-api")

        #expect(folder.name == "acme-api")
        #expect(folder.parent == .named("dev"))
    }
}
