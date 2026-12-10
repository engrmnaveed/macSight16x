// SPDX-License-Identifier: Apache-2.0

@testable import SightActorsSessions
import SightCore
import Testing

// Rule 3 (decision #60 d), the part that fixes the project: a session's project is its root's first known working
// directory, for the session's life. A later change of directory is counted and never followed, so it cannot move a
// session into a project with a wider scope.

@Suite("A session's project is fixed at the first known working directory")
struct SessionProjectTests {
    private func observe(_ paths: [Observed<ObservedString>]) -> SessionProject {
        var project = SessionProject()
        for path in paths {
            project.observe(path, rule: ProjectFixture.rule)
        }
        return project
    }

    @Test func `before any working directory is seen, the project is not known and not fixed`() {
        let project = SessionProject()

        #expect(project.finding == .notKnown(.notReported))
        #expect(!project.isFixed)
        #expect(project.directoryChanges == 0)
    }

    @Test func `the first known working directory fixes the project`() throws {
        let project = observe([ProjectFixture.observed("/Users/example/dev/acme-api")])

        #expect(try project.finding == .project(ProjectFixture.folder("/Users/example/dev/acme-api")))
        #expect(project.isFixed)
        #expect(project.directoryChanges == 0)
    }

    @Test func `a later directory is counted and never followed`() throws {
        let project = observe([
            ProjectFixture.observed("/Users/example/dev/acme-api"),
            ProjectFixture.observed("/Users/example/dev/storefront-web"),
        ])

        #expect(try project.finding == .project(ProjectFixture.folder("/Users/example/dev/acme-api")))
        #expect(project.directoryChanges == 1)
    }

    @Test func `each change from the last directory is counted, including a return to the first`() {
        let first = "/Users/example/dev/acme-api"
        let second = "/Users/example/dev/storefront-web"
        let project = observe([first, second, first, first, second, second].map(ProjectFixture.observed))

        // Six reports: the first fixes the project, two repeat the one before, and three are changes.
        #expect(project.directoryChanges == 3)
    }

    @Test(arguments: [
        // A change is counted against the last directory, not against the first.
        (["a", "b", "b"], 1),
        (["a", "b", "a"], 2),
        (["a", "a", "a"], 0),
        (["a", "b", "c", "c", "a"], 3),
        (["a"], 0),
    ] as [([String], Int)])
    func `a change is counted against the directory before it`(names: [String], changes: Int) {
        let project = observe(names.map { ProjectFixture.observed("/Users/example/dev/\($0)") })

        #expect(project.directoryChanges == changes)
    }

    @Test func `a directory the provider did not give before the first known one only says why`() {
        var project = SessionProject()
        project.observe(.unknown(.notCovered), rule: ProjectFixture.rule)

        #expect(project.finding == .notKnown(.notCovered))
        #expect(!project.isFixed)

        project.observe(.unknown(.notReported), rule: ProjectFixture.rule)

        #expect(project.finding == .notKnown(.notReported))
        #expect(!project.isFixed)
    }

    @Test func `a known directory after unknown ones fixes the project`() throws {
        let project = observe([
            .unknown(.notReported),
            .unknown(.notReported),
            ProjectFixture.observed("/Users/example/dev/acme-api"),
        ])

        #expect(try project.finding == .project(ProjectFixture.folder("/Users/example/dev/acme-api")))
        #expect(project.isFixed)
    }

    @Test func `a directory the provider fails to give after the project is fixed changes nothing`() throws {
        let project = observe([
            ProjectFixture.observed("/Users/example/dev/acme-api"),
            .unknown(.notReported),
            .unknown(.notCovered),
        ])

        #expect(try project.finding == .project(ProjectFixture.folder("/Users/example/dev/acme-api")))
        #expect(project.directoryChanges == 0)
    }

    @Test(arguments: [
        ("/", ProjectFinding.noProject(.root)),
        ("/Users/example", .noProject(.home)),
        ("/Users/example/Library/Caches", .noProject(.ownedByMacOS)),
        ("/private/tmp", .noProject(.ownedByMacOS)),
        ("/Users/example/dev/", .notKnown(.notReported)),
    ])
    func `a first directory that is no project still fixes the session, so a later one cannot make it one`(
        first: String,
        finding: ProjectFinding
    ) {
        let project = observe([
            ProjectFixture.observed(first),
            ProjectFixture.observed("/Users/example/dev/acme-api"),
        ])

        #expect(project.finding == finding)
        #expect(project.isFixed)
        #expect(project.directoryChanges == 1)
    }

    @Test func `a first directory that was cut fixes the project as not known`() {
        let long = ObservedString("/Users/example/dev/" + String(repeating: "a", count: ObservedString.byteLimit))
        let project = observe([.known(long), ProjectFixture.observed("/Users/example/dev/acme-api")])

        #expect(project.finding == .notKnown(.notReported))
        #expect(project.isFixed)
    }

    @Test func `a change that differs only in how Unicode is written is a change`() {
        let project = observe([
            ProjectFixture.observed("/Users/example/dev/caf\u{E9}"),
            ProjectFixture.observed("/Users/example/dev/cafe\u{301}"),
        ])

        #expect(project.directoryChanges == 1)
    }

    @Test func `the finding of an unfixed project has no folder, and a fixed one's has it`() throws {
        #expect(SessionProject().finding.folder == nil)
        #expect(ProjectFinding.noProject(.home).folder == nil)
        #expect(ProjectFinding.notKnown(.notCovered).folder == nil)
        #expect(try ProjectFinding.project(ProjectFixture.folder("/Users/example/dev/acme-api")).folder != nil)
    }
}
