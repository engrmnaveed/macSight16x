// SPDX-License-Identifier: Apache-2.0

@testable import S6Shared
import Testing

/// Each classifier on fixed inputs: what it must call each one.
struct ClassifierTests {
    // MARK: Permission kind

    @Test(arguments: [
        ("Camera", PermissionKind.camera), ("Microphone", .microphone), ("ScreenCapture", .screenRecording),
        ("Accessibility", .accessibility), ("ListenEvent", .inputMonitoring), ("SystemPolicyAllFiles", .fullDiskAccess),
        ("SystemPolicyDocumentsFolder", .documentsFolder), ("AppleEvents", .automation), ("AddressBook", .contacts),
        ("Calendar", .calendars), ("Photos", .photos),
    ])
    func `a documented service name is its kind, alone or after a lead of letters`(name: String, kind: PermissionKind) {
        #expect(withObserved(name) { PermissionClassifier.classify(service: $0) } == ServiceReading(
            kind: kind,
            form: .documentedName
        ))
        #expect(withObserved("kLead" + name) { PermissionClassifier.classify(service: $0) } == ServiceReading(
            kind: kind,
            form: .nameAfterLetters
        ))
    }

    @Test(arguments: [
        "PostEvent", "SystemPolicyDesktopFolder", "camera", "Camera2", "1Camera", "k_Camera", "k Camera", "Camera.",
        "/Camera", String(repeating: "k", count: PermissionClassifier.longestLead + 1) + "Camera",
    ])
    func `any other service is other, and nothing is matched by a loose lead`(service: String) {
        let reading = withObserved(service) { PermissionClassifier.classify(service: $0) }
        #expect(reading == ServiceReading(kind: .other, form: .unmatched))
    }

    @Test func `an empty and an over-long service are told apart and not read`() {
        #expect(withObserved("") { PermissionClassifier.classify(service: $0) }.form == .empty)
        let long = Array(repeating: UInt8(ascii: "k"), count: ObservedBytes.longest) + Array("Camera".utf8)
        #expect(withObserved(long) { PermissionClassifier.classify(service: $0) } == ServiceReading(
            kind: .other,
            form: .tooLong
        ))
    }

    // MARK: Subject

    @Test func `the subject is ours, Terminal or other, and only by bundle identifier`() throws {
        let own = try Samples.own()
        func bucket(_ text: String, _ type: IdentityType = .bundleID, own: OwnIdentity? = nil) -> SubjectBucket {
            withObserved(text) { SubjectClassifier.bucket(identity: $0, type: type, own: own) }
        }
        #expect(bucket("example.sight", own: own) == .ours)
        #expect(bucket("example.sight") == .other)
        #expect(bucket("com.apple.Terminal") == .terminal)
        #expect(bucket("com.apple.Terminal", .executable) == .other)
        #expect(bucket("com.apple.terminal") == .other)
        #expect(bucket("com.apple.Terminal.helper") == .other)
        #expect(bucket("example.sight.s6lab", own: own) == .other)
        #expect(bucket("") == .other)
    }

    // MARK: Process bucket

    @Test func `a process is ours, Apple's, ad hoc, another team's, or nothing`() throws {
        let own = try Samples.own()
        let adHoc = SigningFacts(flags: SigningFlags.adHoc)
        let platform = SigningFacts(isPlatformBinary: true)
        func bucket(_ signing: String, _ team: String, _ facts: SigningFacts = SigningFacts()) -> ProcessBucket {
            withObserved(signing) { signingID in
                withObserved(team) { teamID in
                    ProcessClassifier.bucket(signingID: signingID, teamID: teamID, facts: facts, own: own)
                }
            }
        }
        #expect(bucket("example.sight.s6lab", "EXAMPLE123") == .ourLab)
        #expect(bucket("example.sight", "EXAMPLE123") == .ours)
        #expect(bucket("example.sight.s6lab", "OTHER45678") == .teamSigned)
        #expect(bucket("example.sight.s6lab", "EXAMPLE123", adHoc) == .adHocOrUnsigned)
        #expect(bucket("com.apple.ls", "", platform) == .apple)
        #expect(bucket("a.out", "", adHoc) == .adHocOrUnsigned)
        #expect(bucket("a.out", "") == .adHocOrUnsigned)
        #expect(bucket("com.example.tool", "OTHER45678") == .teamSigned)
        #expect(bucket("example.sight.s6lab", "EXAMPLE1234") == .teamSigned)
    }

    @Test func `with no team of our own, nothing is ours`() throws {
        let unsigned = try #require(OwnIdentity(
            hostBundleID: Samples.hostBundleID,
            labSigningID: Samples.labSigningID,
            team: []
        ))
        let bucket = withObserved("example.sight.s6lab") { signingID in
            withObserved("") { teamID in
                ProcessClassifier.bucket(signingID: signingID, teamID: teamID, facts: SigningFacts(), own: unsigned)
            }
        }
        #expect(bucket == .adHocOrUnsigned)
    }

    @Test func `our own identifiers must look like identifiers`() {
        #expect(OwnIdentity(hostBundleID: [], labSigningID: Samples.labSigningID, team: Samples.team) == nil)
        #expect(OwnIdentity(hostBundleID: Array("a/b".utf8), labSigningID: Samples.labSigningID, team: []) == nil)
        #expect(OwnIdentity(hostBundleID: Samples.hostBundleID, labSigningID: [0], team: []) == nil)
        #expect(OwnIdentity(
            hostBundleID: Samples.hostBundleID,
            labSigningID: Samples.labSigningID,
            team: Array("TEAM.1".utf8)
        ) == nil)
        #expect(OwnIdentity(
            hostBundleID: Array(repeating: UInt8(ascii: "a"), count: 256),
            labSigningID: Samples.labSigningID,
            team: []
        ) == nil)
    }

    @Test func `our identifiers and the home folder print as fixed text`() throws {
        let own = try Samples.own()
        let home = try Samples.home()
        #expect("\(own)" == "OwnIdentity(not shown)")
        #expect("\(home)" == "HomeFolder(not shown)")
        #expect(!String(reflecting: home).contains("tester"))
        var dumped = ""
        dump(home, to: &dumped)
        dump(own, to: &dumped)
        #expect(!dumped.contains("tester") && !dumped.contains("EXAMPLE") && !dumped.contains("sight"))
        #expect(Mirror(reflecting: home).children.isEmpty)
        #expect(Mirror(reflecting: own).children.isEmpty)
    }

    // MARK: Home folder

    @Test(arguments: ["/Users/tester", "/Users/a", "/Users/first.last", "/Users/x_y-z9"])
    func `a home folder is /Users/ and one plain name`(path: String) {
        #expect(withObserved(path) { HomeFolder.validated($0) }?.bytes == Array(path.utf8))
    }

    @Test(arguments: [
        "", "/Users/", "/Users", "/Users/Shared", "/Users/.hidden", "/Users/a/b", "/Users/a/", "/Users/..",
        "/users/tester", "/Volumes/x/Users/tester", "/Users/te ster", "/Users/tëster", "/Users/te\u{0}ster",
        "/Users/" + String(repeating: "a", count: HomeFolder.longestName + 1),
    ])
    func `anything else is not a home folder`(path: String) {
        #expect(withObserved(path) { HomeFolder.validated($0) } == nil)
    }

    // MARK: Watch list

    @Test func `a path is matched to its watch-list entry, or said not to be on it`() throws {
        let home = try Samples.home()
        func target(_ path: String) -> WatchTarget {
            withObserved(path) { WatchList.target(of: $0, home: home) }
        }
        #expect(target("/Users/Shared/S6-decoys/decoy-1.txt") == .decoys)
        #expect(target("/Users/Shared/S6-decoys/") == .decoys)
        #expect(target("/Users/Shared/S6-decoys") == .notOnList)
        #expect(target("/Users/Shared/S6-decoys-not/x") == .notOnList)
        #expect(target("/Users/tester/Documents/x") == .notOnList)
        #expect(target("/Users/Shared/S6-decoys/.../x") == .decoys)
    }

    @Test(arguments: [
        "", "relative/path", "/Users/Shared/S6-decoys/../../../etc/x", "/Users/Shared/S6-decoys/./x",
        "/Users/Shared//S6-decoys/x", "/Users/Shared/S6-decoys/x/..", "/Users/Shared/S6-decoys/x/.",
        "/Users/Shared/S6-decoys/\u{0}",
    ])
    func `a path not in plain form is irregular and matched against nothing`(path: String) {
        #expect(withObserved(path) { WatchList.target(of: $0, home: nil) } == .irregular)
    }

    @Test func `an over-long path is not read`() {
        let long = Array("/Users/Shared/S6-decoys/".utf8) + Array(
            repeating: UInt8(ascii: "a"),
            count: ObservedBytes.longest
        )
        #expect(withObserved(long) { WatchList.target(of: $0, home: nil) } == .tooLong)
    }

    @Test func `the mute targets are the decoy folder alone while the home entries have no paths`() throws {
        let expected = [MuteTarget(bytes: Array("/Users/Shared/S6-decoys/".utf8), match: .folder)]
        #expect(WatchList.muteTargets(home: nil) == expected)
        #expect(try WatchList.muteTargets(home: Samples.home()) == expected)
    }
}
