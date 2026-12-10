// SPDX-License-Identifier: Apache-2.0

@testable import SightActorsSessions
import SightCore
import Testing

// Rule 3 (decision #60 d), review rulings G3 and G4: what is macOS's or a home folder's is decided with ASCII letter
// case
// folded, since the startup volume ignores case by default and folding claims less. The home rules cover every
// account's
// folder directly under `/Users`. More folders are never projects. The cloud folders under `Library` are projects,
// below the root of each provider or container. Identity stays the exact bytes.

@Suite("Which folders are never projects, and the cloud folders that are")
struct ProjectFolderClassesTests {
    @Test(arguments: [
        "/users/example", "/USERS/EXAMPLE", "/Users/EXAMPLE",
    ])
    func `the home folder is recognized in any letter case`(path: String) {
        #expect(ProjectFixture.finding(path) == .noProject(.home))
    }

    @Test(arguments: [
        // macOS's own folders, in other letter case.
        "/SYSTEM/Library", "/system", "/Usr/local/bin", "/TMP/scratch", "/Private/var/folders", "/library/Caches",
        "/applications/Example.app", "/USERS", "/users/shared", "/VOLUMES", "/volumes/Work",
        // The home folder's own, in other letter case.
        "/Users/example/library/Caches", "/Users/example/LIBRARY", "/users/example/Library/Preferences",
        "/Users/example/DESKTOP", "/Users/example/documents", "/Users/example/Applications",
        "/Users/example/applications/Example.app",
    ])
    func `a folder macOS owns is recognized in any letter case`(path: String) {
        #expect(ProjectFixture.finding(path) == .noProject(.ownedByMacOS))
    }

    @Test(arguments: [
        "/Users/example/desktop/acme-api", "/Users/example/DOCUMENTS/acme-api", "/USERS/EXAMPLE/dev/acme-api",
    ])
    func `what is inside a home folder in another letter case can be a project`(path: String) {
        #expect(ProjectFixture.finding(path).folder != nil)
    }

    @Test func `identity stays the exact bytes, whatever the letter case does to what is excluded`() throws {
        let lower = try ProjectFixture.folder("/Users/example/dev/acme-api")
        let upper = try ProjectFixture.folder("/Users/example/dev/ACME-API")
        let home = try ProjectFixture.folder("/USERS/EXAMPLE/dev/acme-api")

        #expect(Set([lower, upper, home]).count == 3)
    }

    // The home rules cover every account's folder.

    @Test(arguments: ["/Users/other", "/Users/Other Person", "/Users/o"])
    func `another account's home folder is a home folder`(path: String) {
        #expect(ProjectFixture.finding(path) == .noProject(.home))
    }

    @Test(arguments: [
        "/Users/other/Library", "/Users/other/Library/Caches/x", "/Users/other/Applications",
        "/Users/other/Desktop", "/Users/other/Documents", "/Users/other/Downloads", "/Users/other/Movies",
        "/Users/other/Music", "/Users/other/Pictures", "/Users/other/Public",
        "/Users/other/.Trash", "/Users/other/.Trash/old-project",
    ])
    func `what macOS makes in another account's home folder is not a project`(path: String) {
        #expect(ProjectFixture.finding(path) == .noProject(.ownedByMacOS))
    }

    @Test(arguments: [
        "/Users/other/dev/acme-api", "/Users/other/Desktop/acme-api", "/Users/other/Documents/acme-api",
        "/Users/Shared/acme-api", "/Users/other/.Trashed/acme-api",
    ])
    func `what is inside another account's home folder can be a project`(path: String) {
        #expect(ProjectFixture.finding(path).folder != nil)
    }

    @Test func `the shared folder is not an account's home folder`() {
        #expect(ProjectFixture.finding("/Users/Shared") == .noProject(.ownedByMacOS))
    }

    @Test func `the home rules apply to the person's own home folder wherever it is`() throws {
        let rule = try #require(ProjectRule(home: "/opt/people/Ada"))

        for path in ["/opt/people/Ada/Library/x", "/opt/people/ada/DESKTOP", "/opt/people/Ada/.Trash/x"] {
            #expect(rule.finding(for: ProjectFixture.observed(path)) == .noProject(.ownedByMacOS), "\(path)")
        }
        #expect(rule.finding(for: ProjectFixture.observed("/opt/people/Ada/dev/acme-api")).folder != nil)
    }

    // What else is never a project.

    @Test(arguments: [
        "/home", "/net", "/Network", "/Network/Servers", "/Network/Servers/files/export/acme-api", "/NETWORK/x",
        "/opt", "/OPT",
        "/Users/example/.Trash", "/Users/example/.Trash/old-project", "/Users/example/.trash/old-project/src",
    ])
    func `these folders are not projects`(path: String) {
        #expect(ProjectFixture.finding(path).folder == nil, "\(path)")
        #expect(ProjectFixture.finding(path) == .noProject(.ownedByMacOS), "\(path)")
    }

    @Test(arguments: ["/opt/example/acme-api", "/opt/homebrew/Cellar", "/Users/example/.Trashed/acme-api"])
    func `what is inside /opt, and a folder that only starts like the trash, can be a project`(path: String) {
        #expect(ProjectFixture.finding(path).folder != nil)
    }

    // Cloud folders: the provider's own root is not a project; a folder below it is.

    @Test(arguments: [
        "/Users/example/Library/CloudStorage", "/Users/example/Library/CloudStorage/Dropbox",
        "/Users/example/Library/CloudStorage/GoogleDrive-person@example.com",
        "/Users/example/Library/Mobile Documents", "/Users/example/Library/Mobile Documents/com~apple~CloudDocs",
        "/Users/example/Library/Mobile Documents/iCloud~com~example~Notes",
        "/Users/example/Library/CloudStorageX/Dropbox/acme-api", "/Users/example/Library/Mobile Documents X/a/b",
        "/Users/example/Library/Caches/Dropbox/acme-api/src", "/Users/example/Library/Application Support/a/b/c",
    ])
    func `the roots of the cloud folders, and the rest of Library, are not projects`(path: String) {
        #expect(ProjectFixture.finding(path).folder == nil, "\(path)")
    }

    @Test(arguments: [
        "/Users/example/Library/CloudStorage/Dropbox/acme-api",
        "/Users/example/Library/CloudStorage/Dropbox/work/acme-api",
        "/Users/example/Library/CloudStorage/OneDrive-Example/acme-api",
        "/Users/example/Library/Mobile Documents/com~apple~CloudDocs/acme-api",
        "/Users/example/Library/Mobile Documents/com~apple~CloudDocs/dev/acme-api",
        "/Users/example/Library/Mobile Documents/iCloud~com~example~Notes/acme-api",
        // Another account's, and in other letter case.
        "/Users/other/Library/CloudStorage/Dropbox/acme-api",
        "/users/example/library/cloudstorage/Dropbox/acme-api",
        "/Users/example/LIBRARY/MOBILE DOCUMENTS/com~apple~CloudDocs/acme-api",
    ])
    func `a folder below the root of a cloud folder is a project like any other`(path: String) {
        #expect(ProjectFixture.finding(path).folder != nil, "\(path)")
    }

    @Test func `a cloud folder's project is named by its own folder, like any other`() throws {
        let folder = try ProjectFixture.folder("/Users/example/Library/CloudStorage/Dropbox/acme-api")

        #expect(folder.name == "acme-api")
        #expect(folder.parent == .named("Dropbox"))
    }

    @Test func `the cloud folders of the person's own home folder away from Users work the same`() throws {
        let rule = try #require(ProjectRule(home: "/opt/people/Ada"))

        #expect(rule.finding(for: ProjectFixture.observed("/opt/people/Ada/Library/CloudStorage/Dropbox"))
            .folder == nil)
        #expect(
            rule.finding(for: ProjectFixture.observed("/opt/people/Ada/Library/CloudStorage/Dropbox/acme-api")).folder
                != nil
        )
    }
}
