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

    // MARK: The bucket of a process

    /// A signature of the kind the signed build has: a development signature, from a message version that says so.
    static let trusted = SigningFacts(category: SignatureCategory.development)

    @Test func `a process is ours, Apple's, ad hoc, another team's, or nothing`() throws {
        let own = try Samples.own()
        let adHoc = SigningFacts(flags: SigningFlags.adHoc, category: SignatureCategory.development)
        let platform = SigningFacts(isPlatformBinary: true)
        func bucket(_ signing: String, _ team: String, _ facts: SigningFacts = Self.trusted) -> ProcessBucket {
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

    /// Every category the SDK declares, and none (a message version below 10): only a development or Developer ID
    /// signature makes a program that carries our team ours. A program signed on the Mac that claims our team is
    /// another team's.
    @Test(arguments: [nil] + (UInt32(0) ... 11).map { Optional($0) })
    func `a program is ours only with a development or Developer ID signature`(category: UInt32?) throws {
        let own = try Samples.own()
        let facts = SigningFacts(category: category)
        let answer = withObserved("example.sight.s6lab") { signingID in
            withObserved("EXAMPLE123") { teamID in
                ProcessClassifier.bucket(signingID: signingID, teamID: teamID, facts: facts, own: own)
            }
        }
        let ours = category == SignatureCategory.development || category == SignatureCategory.developerID
        #expect(answer == (ours ? .ourLab : .teamSigned))
        #expect(SignatureCategory.isOurs(category) == ours)
        #expect((UInt32(0) ... 11).filter { SignatureCategory.isOurs($0) } == [3, 6])
    }

    /// Made-up browser signatures, since the real ones are placeholders: a browser is its signing identifier with its
    /// signer, Safari's the platform and the others' their team, with a category that signer gives, and never when ad
    /// hoc.
    static let team = BrowserTeam(Array("BROWSER123".utf8))
    static func browsers() throws -> [(bucket: ProcessBucket, signature: BrowserSignature?)] {
        let team = try #require(Self.team)
        let safari = try #require(BrowserSignature(signingID: Array("example.safari".utf8), signer: .platform))
        let chrome = try #require(BrowserSignature(signingID: Array("example.chrome".utf8), signer: .team(team)))
        return [(.safari, safari), (.chrome, chrome), (.firefox, nil)]
    }

    static func browserBucket(
        _ signing: String,
        _ teamID: String,
        _ facts: SigningFacts,
        _ browsers: [(bucket: ProcessBucket, signature: BrowserSignature?)]
    ) -> ProcessBucket {
        withObserved(signing) { signingID in
            withObserved(teamID) { teamBytes in
                ProcessClassifier.bucket(
                    signingID: signingID,
                    teamID: teamBytes,
                    facts: facts,
                    own: nil,
                    browsers: browsers
                )
            }
        }
    }

    @Test func `a browser is its signing identifier with its signer, never the identifier alone`() throws {
        let browsers = try Self.browsers()
        let developerID = SigningFacts(category: SignatureCategory.developerID)
        func bucket(_ signing: String, _ teamID: String, _ facts: SigningFacts = developerID) -> ProcessBucket {
            Self.browserBucket(signing, teamID, facts, browsers)
        }
        let platform = SigningFacts(isPlatformBinary: true, category: SignatureCategory.platform)
        #expect(bucket("example.safari", "", platform) == .safari)
        #expect(bucket("example.safari", "") == .adHocOrUnsigned)
        #expect(bucket("example.safari", "OTHER45678") == .teamSigned)
        #expect(bucket("example.safari", "", SigningFacts(flags: SigningFlags.adHoc, isPlatformBinary: true)) == .apple)
        #expect(bucket("example.chrome", "BROWSER123") == .chrome)
        #expect(bucket("example.chrome", "BROWSER123", SigningFacts(category: SignatureCategory.appStore)) == .chrome)
        #expect(bucket("example.chrome", "OTHER45678") == .teamSigned)
        #expect(bucket("example.chrome", "", platform) == .apple)
        #expect(bucket("example.chrome", "") == .adHocOrUnsigned)
        #expect(bucket("example.chrome", "BROWSER123", SigningFacts(flags: SigningFlags.adHoc)) == .adHocOrUnsigned)
        #expect(bucket("example.chrome", "BROWSER1234") == .teamSigned)
        #expect(bucket("example.firefox", "BROWSER123") == .teamSigned)
    }

    /// Every category the SDK declares, and none (a message version below 10): a browser of a team is that browser
    /// only with a Developer ID or App Store signature, and Safari only as a platform binary the platform validated. A
    /// program signed on the Mac that claims a browser's team, as anyone can sign one, is not that browser.
    @Test(arguments: [nil] + (UInt32(0) ... 11).map { Optional($0) })
    func `a browser is that browser only with a signature of the kind its signer gives`(category: UInt32?) throws {
        let browsers = try Self.browsers()
        let chrome = Self.browserBucket("example.chrome", "BROWSER123", SigningFacts(category: category), browsers)
        let byTeam = category == SignatureCategory.developerID || category == SignatureCategory.appStore
        #expect(chrome == (byTeam ? .chrome : .teamSigned))
        let safari = Self.browserBucket(
            "example.safari",
            "",
            SigningFacts(isPlatformBinary: true, category: category),
            browsers
        )
        #expect(safari == (category == SignatureCategory.platform ? .safari : .apple))
        #expect((UInt32(0) ... 11).filter { SignatureCategory.isBrowsers($0, signer: .platform) } == [1])
        let team = try #require(Self.team)
        #expect((UInt32(0) ... 11).filter { SignatureCategory.isBrowsers($0, signer: .team(team)) } == [4, 6])
    }

    @Test func `a program signed on the Mac that claims a browser's team is not that browser`() throws {
        // LOCAL_SIGNING, 7 in ESTypes.h: what a program signed on the Mac carries, with any team it is given.
        let local = SigningFacts(category: 7)
        let browsers = try Self.browsers()
        #expect(Self.browserBucket("example.chrome", "BROWSER123", local, browsers) == .teamSigned)
    }

    @Test func `with no team of our own, nothing is ours`() throws {
        let unsigned = try #require(OwnIdentity(
            hostBundleID: Samples.hostBundleID,
            labSigningID: Samples.labSigningID,
            team: []
        ))
        let bucket = withObserved("example.sight.s6lab") { signingID in
            withObserved("") { teamID in
                ProcessClassifier.bucket(signingID: signingID, teamID: teamID, facts: Self.trusted, own: unsigned)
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

    @Test(arguments: [
        "/Users/tester", "/Users/a", "/Users/first.last", "/Users/x_y-z9", "/Users/sharedx", "/Users/Share",
    ])
    func `a home folder is /Users/ and one plain name`(path: String) {
        #expect(withObserved(path) { HomeFolder.validated($0) }?.bytes == Array(path.utf8))
    }

    @Test(arguments: [
        "", "/Users/", "/Users", "/Users/Shared", "/Users/shared", "/Users/SHARED", "/Users/sHaReD", "/Users/.hidden",
        "/Users/a/b", "/Users/a/", "/Users/..",
        "/users/tester", "/Volumes/x/Users/tester", "/Users/te ster", "/Users/tëster", "/Users/te\u{0}ster",
        "/Users/" + String(repeating: "a", count: HomeFolder.longestName + 1),
    ])
    func `anything else is not a home folder`(path: String) {
        #expect(withObserved(path) { HomeFolder.validated($0) } == nil)
    }
}

// MARK: Watch list

extension ClassifierTests {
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
        ("/.ssh/id_made_up", WatchTarget.keys), ("/.gnupg/private-keys-v1.d/x", .keys),
        ("/Library/Keychains/login.keychain-db", .keys), ("/.aws/credentials", .cloudLogins),
        ("/.config/gcloud/application_default_credentials.json", .cloudLogins), ("/.azure/config", .cloudLogins),
        ("/.kube/config", .cloudLogins), ("/Library/Safari/History.db", .safariProfile),
        ("/Library/Containers/com.apple.Safari/Data/Library/Safari/SafariTabs.db", .safariProfile),
        ("/Library/Containers/com.apple.Safari/Data/Library/Cookies/Cookies.binarycookies", .safariProfile),
        ("/Library/Application Support/Google/Chrome/Default/History", .chromeProfile),
        ("/Library/Application Support/Firefox/Profiles/x/places.sqlite", .firefoxProfile),
        // Beside them, and not in them.
        ("/.sshd/x", .notOnList), ("/.ssh", .notOnList), ("/.config/other/x", .notOnList),
        ("/Library/Caches/Google/Chrome/Default/x", .notOnList),
        ("/Library/Containers/com.apple.Safari/Data/Library/WebKit/x", .notOnList),
        ("/Library/Application Support/Firefox/profiles.ini", .notOnList),
    ])
    func `a path in the home folder is matched to its entry, for the known home alone`(
        path: String, expected: WatchTarget
    ) throws {
        let home = try Samples.home()
        let own = home.bytes + Array(path.utf8)
        #expect(withObserved(own) { WatchList.target(of: $0, home: home) } == expected)
        // Another account's, and before a home folder is known.
        #expect(withObserved("/Users/someone" + path) { WatchList.target(of: $0, home: home) } == .notOnList)
        #expect(withObserved(own) { WatchList.target(of: $0, home: nil) } == .notOnList)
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

    @Test func `the mute targets are the decoy folder alone until a home folder is known, then the home's places too`(
    ) throws {
        let decoys = MuteTarget(bytes: Array("/Users/Shared/S6-decoys/".utf8), match: .folder)
        #expect(WatchList.muteTargets(home: nil) == [decoys])
        let home = try Samples.home()
        let known = WatchList.muteTargets(home: home)
        #expect(known.first == decoys)
        #expect(known.count == WatchList.paths.count)
        #expect(known.dropFirst().map(\.bytes) == WatchList.paths.dropFirst().map { home.bytes + $0.text })
    }
}

// MARK: The browser rule's two other conditions

extension ClassifierTests {
    /// Safari's signer is the platform: the platform category on a program that is not a platform binary does not make
    /// it Safari, with or without a team.
    @Test func `the platform category alone is not Safari, which is a platform binary too`() throws {
        let browsers = try Self.browsers()
        let categoryAlone = SigningFacts(isPlatformBinary: false, category: SignatureCategory.platform)
        #expect(Self.browserBucket("example.safari", "", categoryAlone, browsers) == .adHocOrUnsigned)
        #expect(Self.browserBucket("example.safari", "OTHER45678", categoryAlone, browsers) == .teamSigned)
        let platformBinary = SigningFacts(isPlatformBinary: true, category: SignatureCategory.platform)
        #expect(Self.browserBucket("example.safari", "", platformBinary, browsers) == .safari)
    }

    /// An ad hoc signature is never a browser, whatever category, team or platform flag it carries with it.
    @Test func `an ad hoc signature is never a browser`() throws {
        let browsers = try Self.browsers()
        for category in [SignatureCategory.developerID, SignatureCategory.appStore] {
            let adHoc = SigningFacts(flags: SigningFlags.adHoc, category: category)
            #expect(Self.browserBucket("example.chrome", "BROWSER123", adHoc, browsers) == .adHocOrUnsigned)
        }
        let adHocPlatform = SigningFacts(
            flags: SigningFlags.adHoc,
            isPlatformBinary: true,
            category: SignatureCategory.platform
        )
        #expect(Self.browserBucket("example.safari", "", adHocPlatform, browsers) == .apple)
    }
}
