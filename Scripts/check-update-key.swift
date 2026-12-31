// SPDX-License-Identifier: Apache-2.0

// Checks where the app asks for updates, the key it checks them with, and the settings that hold the update library
// (docs/engineering/updates.md §3).
//
//     swift Scripts/check-update-key.swift                  what stands in the repository
//     swift Scripts/check-update-key.swift --built APP      a built app that is not a release: it must have no address
//                                                           and no key
//     swift Scripts/check-update-key.swift --release APP    a release: it must have the ones in project.yml, and the
//                                                           repository must be as it has to be
//     swift Scripts/check-update-key.swift --verify-file FILE PUBLIC SIGNATURE
//                                                           only verify one signature for make-version-list
//
// The locks are judged by what a build gets and not by what a file says: project.yml can name a setting in ways that no
// search of its text finds (another file it includes, a template, an escaped name, a target's own settings file). So
// this script has `xcodegen` generate the project in a temporary folder and reads that, as Xcode will. Then it asks
// `xcodebuild` for the settings of every target in every configuration. It builds nothing, and the project it asks
// about names no package, so none is fetched. In the repository it holds:
//
// - update-setting: the seven settings that say what a build has. The address and the key are in a slot each, and reach
//   the app only through the switch SIGHT_UPDATES, which is empty. They are the project's, the same in every
//   configuration, and nothing else in the generated project names them: no target, no other setting, no scheme and no
//   other part. A settings file that the project or a target takes more from is one of `baseFiles` below. And nothing
//   there holds a ${…}, into which XcodeGen puts a text from the environment unless it is asked not to;
// - update-script: a build of the project runs nothing of its own: no script phase, no build rule, no other build tool,
//   no package's plugin, and no action before or after one of a scheme's. A script there has every setting in its
//   environment, the address and the key among them, and need not name them. Instead of one: `insteadOfAScript` below;
// - update-build: what every target gets in every configuration, with made-up values in both slots. Without the switch
//   on the command line it is neither an address nor a key, whatever stands in the environment or in a person's own
//   Config/Signing.local.xcconfig; with it, both reach the app;
// - update-switch: no other file of the repository names one of the seven, but the ones in `mayNameTheSwitch` below and
//   documents. Every file that git keeps, or would, is searched by its bytes, whatever its kind and its encoding;
// - update-strings: no strings file holds a name of the library's settings. A localized InfoPlist.strings goes before
//   Info.plist (docs/engineering/updates.md §3.2);
// - update-slots: both slots hold something, or neither does, and the signature of the key check is there only with
//   them;
// - update-address: the address is written as https://<host name>/<number>/appcast.xml and no other way: no user name,
//   port, query, capital letter or internet address in numbers, and no name that is reserved for examples;
// - update-address-twice: the host name stands in no source or text of the app. The address has one place;
// - update-key: the key is 32 bytes in base64, written the one right way, and is no weak key (one that anyone can sign
//   for) and no example key whose private half is published;
// - update-key-slip: Config/Updates/key-check.signature is a signature of Config/Updates/key-check.txt by that key.
//   A key copied with one wrong letter is mostly still a sound key, and only this finds it;
// - update-plist: the app takes App/Info.plist in every configuration, as it is, and the file holds exactly the keys in
//   `librarySettings` and `otherPlistKeys` below, each with its value. A setting that the pinned release of the library
//   does not know is refused by name: it would hold nothing, and read as if it did. Once the pin moves to a release
//   that knows it, the setting is asked for. No file of the app is named as one that the system would take in its
//   place (`isStandIn`).
//
// In a built app (update-built) it looks at the finished Info.plist, whatever put a key there: the same settings of the
// library and no other, no exception to the system's rules on network addresses and on what may change the app, and
// the address and the key as above. And it looks into every strings file of the app, in every language, and for a file
// that stands in for the Info.plist. With `--release` it looks at the repository too.
//
// First it runs on made-up repositories with deliberate mistakes, a key with one wrong letter in each place among them,
// on a project of deliberate mistakes that goes through `xcodegen` and `xcodebuild` the same way, and on made-up apps.
// It fails unless it reports each mistake by its rule and nothing in the ones without a mistake. The keys for that are
// made from fixed texts as it runs; no private key is in the repository.
//
// What it does not see: whether the address and the key are the maintainer's. A change that replaces both, with a
// signature that fits, passes, and is for the maintainer to see before merging it (docs/engineering/updates.md §3.3).
// And a script of the repository, run by hand or by another script, that puts the name of the switch together from
// parts, or writes an address and a key into a finished app and names no setting. `--built` finds an app they made, and
// `--release` on the very app that is published is the last word on it.
//
// Prints one line per problem and exits with status 1 if there is any.

// `swift` runs a script from a single file, so this one is longer than SwiftLint's file length limit.
// swiftlint:disable file_length

import CryptoKit
import Foundation

enum Rule: String {
    case setting = "update-setting"
    case script = "update-script"
    case build = "update-build"
    case switchElsewhere = "update-switch"
    case strings = "update-strings"
    case slots = "update-slots"
    case address = "update-address"
    case addressTwice = "update-address-twice"
    case key = "update-key"
    case slip = "update-key-slip"
    case plist = "update-plist"
    case built = "update-built"
}

struct Finding: Hashable {
    /// The file, and the line where one says more, as `path` or `path:line`.
    let place: String
    let rule: Rule
    let message: String
}

// MARK: - The names

let projectPath = "project.yml"
let plistPath = "App/Info.plist"
let textPath = "Config/Updates/key-check.txt"
let signaturePath = "Config/Updates/key-check.signature"
let scriptPath = "Scripts/check-update-key.swift"
let manifestPath = "Packages/SightUpdates/Package.swift"

let theSwitch = "SIGHT_UPDATES"
let feedSetting = "SIGHT_UPDATE_FEED"
let keySetting = "SIGHT_UPDATE_KEY"
let feedSlot = "SIGHT_UPDATE_FEED_YES"
let keySlot = "SIGHT_UPDATE_KEY_YES"
let feedKey = "SUFeedURL"
let publicKeyKey = "SUPublicEDKey"

/// How every name of a setting of ours that has to do with updates starts, the switch included.
let settingStem = "SIGHT_UPDATE"

/// The files that may name the switch or the slots, beside documents (`isForPeople`). project.yml is judged as it is
/// generated, every part of it. The script that makes a release is here, with its tests: it alone passes
/// SIGHT_UPDATES=YES.
let mayNameTheSwitch: Set<String> = [
    projectPath, plistPath, scriptPath, "Scripts/make-release", "Scripts/test-make-release",
]

/// The settings that hold one value and no other. The two that end in an underscore are what a build without the switch
/// reads. If nothing set them, the environment or a person's own settings file could.
let fixedSettings = [
    theSwitch: "",
    feedSetting: "$(SIGHT_UPDATE_FEED_$(SIGHT_UPDATES))",
    keySetting: "$(SIGHT_UPDATE_KEY_$(SIGHT_UPDATES))",
    "SIGHT_UPDATE_FEED_": "",
    "SIGHT_UPDATE_KEY_": "",
]

/// The settings files that the project or a target of it may take settings from.
let baseFiles: Set<String> = ["Config/Signing.xcconfig"]

/// The settings with which a build changes what it reads as Info.plist.
let plistChangers: Set<String> = [
    "INFOPLIST_PREPROCESS", "INFOPLIST_PREFIX_HEADER", "INFOPLIST_PREPROCESSOR_DEFINITIONS",
    "INFOPLIST_OTHER_PREPROCESSOR_FLAGS",
]

/// The names besides the library's own (`SU…`) that no strings file may hold: what the library reads of the app, and
/// two rules of the system's that it goes by.
let otherNamesInNoStringsFile: Set<String> = [
    "CFBundleVersion", "CFBundleShortVersionString", "NSAppTransportSecurity", "NSUpdateSecurityPolicy",
]

/// The endings of the files that hold texts by name: as written, and as Xcode builds them.
let stringsEndings: Set<String> = ["strings", "stringsdict", "loctable", "xcstrings"]

// MARK: - The app's settings

/// A value in a property list, told apart by its kind: `<true/>` is not `<integer>1</integer>`.
enum PlistValue: Equatable, CustomStringConvertible {
    case text(String)
    case flag(Bool)
    case whole(Int)
    case other

    init(_ value: Any) {
        if let text = value as? String {
            self = .text(text)
        } else if let number = value as? NSNumber {
            if CFGetTypeID(number) == CFBooleanGetTypeID() {
                self = .flag(number.boolValue)
            } else {
                self = CFNumberIsFloatType(number) ? .other : .whole(number.intValue)
            }
        } else {
            self = .other
        }
    }

    var description: String {
        switch self {
        case let .text(text): "the text \"\(text)\""
        case let .flag(flag): flag ? "true" : "false"
        case let .whole(number): "the whole number \(number)"
        case .other: "a value of another kind"
        }
    }
}

/// A release of the library, such as 2.10.1.
struct Release: Comparable, CustomStringConvertible {
    let parts: [Int]

    init(_ parts: Int...) {
        self.parts = parts
    }

    /// `nil` unless the text is three whole numbers with points between them.
    init?(text: some StringProtocol) {
        let parts = text.split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }
        guard parts.count == 3, !parts.contains(nil) else { return nil }
        self.parts = parts.compactMap(\.self)
    }

    var description: String {
        parts.map(String.init).joined(separator: ".")
    }

    static func < (lhs: Self, rhs: Self) -> Bool {
        lhs.parts.lexicographicallyPrecedes(rhs.parts)
    }
}

/// A setting of the update library that App/Info.plist holds, and why.
struct LibrarySetting {
    let key: String
    let value: PlistValue
    /// The first release that knows the setting; `nil` if every release that could be pinned does.
    let since: Release?
    let why: String
}

let librarySettings = [
    LibrarySetting(
        key: feedKey, value: .text("$(SIGHT_UPDATE_FEED)"), since: nil,
        why: "the address of the list of versions, empty in every build but a release"
    ),
    LibrarySetting(
        key: publicKeyKey, value: .text("$(SIGHT_UPDATE_KEY)"), since: nil,
        why: "the public half of the update key, empty in every build but a release"
    ),
    LibrarySetting(
        key: "SURequireSignedFeed", value: .flag(true), since: nil,
        why: "a list that the update key did not sign is not believed"
    ),
    LibrarySetting(
        key: "SUVerifyUpdateBeforeExtraction", value: .flag(true), since: nil,
        why: "a download is checked before it is unpacked"
    ),
    LibrarySetting(
        key: "SUAllowsAutomaticUpdates", value: .flag(false), since: nil,
        why: "nothing is downloaded or installed before the person asks for it"
    ),
    LibrarySetting(
        key: "SUEnableAutomaticChecks", value: .flag(true), since: nil,
        why: "the check is on until the person turns it off, and the library never asks in a window of its own"
    ),
    LibrarySetting(
        key: "SUScheduledCheckInterval", value: .whole(86400), since: nil,
        why: "once a day"
    ),
    LibrarySetting(
        key: "SURequireFeedBundleIdentifier", value: .flag(true), since: Release(2, 11, 0),
        why: "a list that is not for this app is not believed"
    ),
    LibrarySetting(
        key: "SUAllowsPackageUpdates", value: .flag(false), since: Release(2, 11, 0),
        why: "an installer package is refused"
    ),
]

/// The keys of App/Info.plist that are not the library's.
let otherPlistKeys: [String: PlistValue] = [
    "SightBuildCommit": .text("$(SIGHT_BUILD_COMMIT)"),
    "SightBuildModified": .text("$(SIGHT_BUILD_MODIFIED)"),
]

/// Whether a release of the library knows a setting.
func isKnown(_ setting: LibrarySetting, to release: Release) -> Bool {
    setting.since.map { release >= $0 } ?? true
}

// MARK: - The key

/// The published example keys of RFC 8032, section 7.1: their private halves are printed beside them.
let exampleKeys = [
    "d75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a",
    "3d4017c3e843895a92b70aa74d1b7ebc9c982ccf2ec4968cc0cd55f12af4660c",
    "fc51cd8e6218a1a38da47ed00230f0580816ed13ba3303ac5deb911548908025",
    "278117fc144c72340f67d0f2316e8386ceffbf2b2428c9c51fef7c597f1d426e",
    "ec172b93ad5e563bf4932c70e1245034c35467ef2efd4d64ebf819683467e2bf",
]

/// The values of y, with the bit for the sign of x clear, of the points of small order: 0, 1, p - 1, and the two of the
/// points of order 8. With such a key, a signature that needs no private key can verify, so anyone could sign.
/// `DataFileKeys` (SightActorsSessions) refuses the same points for data files, and says where the values are from.
let smallOrderY: [[UInt8]] = [
    [UInt8](repeating: 0, count: 32),
    [1] + [UInt8](repeating: 0, count: 31),
    [0xEC] + [UInt8](repeating: 0xFF, count: 30) + [0x7F],
    [
        0x26, 0xE8, 0x95, 0x8F, 0xC2, 0xB2, 0x27, 0xB0, 0x45, 0xC3, 0xF4, 0x89, 0xF2, 0xEF, 0x98, 0xF0,
        0xD5, 0xDF, 0xAC, 0x05, 0xD3, 0xC6, 0x33, 0x39, 0xB1, 0x38, 0x02, 0x88, 0x6D, 0x53, 0xFC, 0x05,
    ],
    [
        0xC7, 0x17, 0x6A, 0x70, 0x3D, 0x4D, 0xD8, 0x4F, 0xBA, 0x3C, 0x0B, 0x76, 0x0D, 0x10, 0x67, 0x0F,
        0x2A, 0x20, 0x53, 0xFA, 0x2C, 0x39, 0xCC, 0xC6, 0x4E, 0xC7, 0xFD, 0x77, 0x92, 0xAC, 0x03, 0x7A,
    ],
]

/// Whether the y coordinate, the low 255 bits, is not below the field prime 2^255 - 19: a second way to write a point.
func isWrittenTwice(_ bytes: [UInt8]) -> Bool {
    bytes[31] & 0x7F == 0x7F && bytes[1 ... 30].allSatisfy { $0 == 0xFF } && bytes[0] >= 0xED
}

/// The bytes a base64 text stands for, or `nil` unless there are `count` of them and the text is the one right way to
/// write them.
func bytes(ofBase64 text: String, count: Int) -> [UInt8]? {
    guard let data = Data(base64Encoded: text), data.count == count, data.base64EncodedString() == text else {
        return nil
    }
    return [UInt8](data)
}

/// What is wrong with a key by itself, or `nil`. The keys this script makes up are refused as the published examples
/// are, since anyone can make them again. Only a made-up repository may hold one, any but the first.
func problem(withKey text: String, isMadeUp: Bool) -> String? {
    guard let bytes = bytes(ofBase64: text, count: 32) else {
        return "the key is not 32 bytes in base64, 43 letters and one =, as Sparkle's generate_keys prints it"
    }
    var withoutSign = bytes
    withoutSign[31] &= 0x7F
    if smallOrderY.contains(withoutSign) || isWrittenTwice(bytes) {
        return "the key is a weak one: a signature for it can be made without a private key"
    }
    let hex = bytes.map { String(format: "%02x", $0) }.joined()
    let ours = (isMadeUp ? [1] : Array(madeUpKeyNumbers)).map { base64(madeUpKey($0)) }
    if exampleKeys.contains(hex) || ours.contains(text) {
        return "the key is a published example, and so is its private half"
    }
    return nil
}

/// Whether a signature, as base64, is one of a text by a key.
func isSigned(_ text: Data, signature: String, key: String) -> Bool {
    guard let keyBytes = bytes(ofBase64: key, count: 32),
          let signatureBytes = bytes(ofBase64: signature, count: 64),
          let publicKey = try? Curve25519.Signing.PublicKey(rawRepresentation: keyBytes)
    else { return false }
    return publicKey.isValidSignature(signatureBytes, for: text)
}

// MARK: - The address

/// The host name of an address that is written the one way it may be, or `nil`.
func host(ofAddress address: String) -> String? {
    let label = "[a-z0-9](?:[a-z0-9-]*[a-z0-9])?"
    let pattern = "^https://((?:\(label)\\.)+[a-z]{2,})/[1-9][0-9]{0,3}/appcast\\.xml$"
    guard let regex = try? NSRegularExpression(pattern: pattern),
          let match = regex.firstMatch(in: address, range: NSRange(address.startIndex..., in: address)),
          match.range.length == address.utf16.count,
          let range = Range(match.range(at: 1), in: address)
    else { return nil }
    return String(address[range])
}

/// Names that never lead to a real host: RFC 2606 and RFC 6761 reserve them.
func isReserved(_ host: String) -> Bool {
    let endings = ["example", "test", "invalid", "localhost", "local", "example.com", "example.net", "example.org"]
    return endings.contains { host == $0 || host.hasSuffix("." + $0) }
}

/// What is wrong with an address, or `nil`.
func problem(withAddress address: String) -> String? {
    guard let host = host(ofAddress: address) else {
        return "the address is not written as https://<host name>/<number>/appcast.xml, in small letters, "
            + "with nothing before the host name and nothing after the file's"
    }
    return isReserved(host) ? "the address names \(host), which is reserved for examples" : nil
}

// MARK: - What is checked

/// What the check reads of the repository.
struct Repository {
    var project: Project
    /// `nil` if the file cannot be read as a dictionary.
    var plist: [String: PlistValue]?
    var text: Data
    /// `nil` if there is no such file.
    var signature: String?
    /// The release of the library that the package's manifest pins.
    var release: Release
    /// Every file that git keeps, or would.
    var files: [RepositoryFile]
    /// Whether it is one that this script made up, which may hold a key it made up.
    var isMadeUp = false
}

/// A file of the repository. Its contents are `nil` when it cannot be read, or leads to something that is not one.
struct RepositoryFile {
    let path: String
    let contents: Data?
}

/// The project as XcodeGen generates it, with its templates, groups of settings and included files worked in.
struct Project {
    var configurations: [Configuration]
    var targets: [Target]
    /// Everything else that XcodeGen generates: every other object of the project file, and every file beside it.
    var parts: [Part] = []

    struct Target {
        let name: String
        let isApp: Bool
        var configurations: [Configuration]
    }

    struct Part {
        /// The target or the scheme it is of, or `the project`.
        let owner: String
        /// What Xcode calls its kind, or the file's name.
        let kind: String
        /// Everything it says.
        let contents: Data
        /// Whether a build runs it, or a scheme before or after one. True too where this check cannot tell.
        let isRun: Bool
    }
}

/// What one configuration sets, of the project or of a target.
struct Configuration {
    let name: String
    /// By name. The values of a list stand after each other, with a space between two.
    var settings: [String: String]
    /// The settings file it takes more from, by its path in the repository, or `nil`.
    var baseFile: String?
}

/// The address and the key that the slots hold, and what is wrong with the settings of the project.
struct ProjectSettings {
    var feed = ""
    var key = ""
    var findings: [Finding] = []
}

func place(_ configuration: Configuration, of target: Project.Target? = nil) -> String {
    "\(projectPath): \(target?.name ?? "the project"), \(configuration.name)"
}

/// Reads the seven settings. Each configuration of the project holds them, alike, and nothing else names one.
func projectSettings(in project: Project) -> ProjectSettings {
    var result = ProjectSettings()
    for (offset, configuration) in project.configurations.enumerated() {
        let place = place(configuration)
        for name in (Array(fixedSettings.keys) + [feedSlot, keySlot]).sorted()
            where configuration.settings[name] == nil
        {
            result.findings.append(Finding(place: place, rule: .setting, message: "\(name) is missing"))
        }
        let (feed, key) = (configuration.settings[feedSlot] ?? "", configuration.settings[keySlot] ?? "")
        if offset == 0 {
            (result.feed, result.key) = (feed, key)
        } else if (feed, key) != (result.feed, result.key) {
            result.findings.append(Finding(
                place: place, rule: .setting, message: "its two slots hold something else than another configuration's"
            ))
        }
        result.findings += settingFindings(configuration, at: place, mayHoldTheSeven: true)
    }
    for target in project.targets {
        for configuration in target.configurations {
            result.findings += settingFindings(configuration, at: place(configuration, of: target))
        }
    }
    if project.configurations.isEmpty || !project.targets.contains(where: \.isApp) {
        result.findings.append(Finding(
            place: projectPath, rule: .setting, message: "it has no configuration, or no app, as this check reads it"
        ))
    }
    return result
}

/// Every setting of one configuration that names one of the seven and may not, and a settings file that is not one of
/// `baseFiles`.
func settingFindings(_ configuration: Configuration, at place: String, mayHoldTheSeven: Bool = false) -> [Finding] {
    var findings: [Finding] = []
    for (name, value) in configuration.settings.sorted(by: { $0.key < $1.key })
        where name.contains(settingStem) || value.contains(settingStem)
    {
        let isSlot = name == feedSlot || name == keySlot
        if mayHoldTheSeven, isSlot ? !value.contains("$") : fixedSettings[name] == value {
            continue
        }
        findings.append(Finding(
            place: place, rule: .setting,
            message: "\(name) names a setting of the app's updates, and is not one of the seven that may, with its "
                + "value: in settings, base, of \(projectPath)"
        ))
    }
    if configuration.settings.contains(where: { ($0.key + " " + $0.value).contains(fromEnvironment) }) {
        findings.append(Finding(place: place, rule: .setting, message: fromEnvironmentMessage))
    }
    if let file = configuration.baseFile, !baseFiles.contains(file) {
        findings.append(Finding(
            place: place, rule: .setting,
            message: "it takes settings from \(file). Only \(baseFiles.sorted().joined(separator: ", ")) may be such "
                + "a file. If this one is meant, add it to `baseFiles` in \(scriptPath)"
        ))
    }
    return findings
}

/// The kinds of object that make up a project file and run nothing of their own. The files they lead to are the
/// repository's, which are searched by their bytes.
let quietKinds: Set<String> = [
    "PBXAggregateTarget", "PBXBuildFile", "PBXContainerItemProxy", "PBXCopyFilesBuildPhase", "PBXFileReference",
    "PBXFrameworksBuildPhase", "PBXGroup", "PBXNativeTarget", "PBXProject", "PBXResourcesBuildPhase",
    "PBXSourcesBuildPhase", "PBXTargetDependency", "PBXVariantGroup", "XCBuildConfiguration", "XCConfigurationList",
    "XCLocalSwiftPackageReference", "XCSwiftPackageProductDependency",
]

/// What to do where a script seems to be needed, as CONTRIBUTING.md says it.
let insteadOfAScript = "a file goes into the app as a resource (`buildPhase: resources`) or by a phase that copies "
    + "files. A file that has to be made is made by a script in Scripts/ and committed. What a finished app needs, the "
    + "script that makes a release does after the build"

/// Every part of the project beside its settings that names one of the seven, and every one that a build would run.
///
/// What a build runs has every setting in its environment, so it can take the address and the key and name neither.
/// So the names are not enough there, and the project may hold nothing that is run.
func partFindings(_ project: Project) -> [Finding] {
    project.parts.flatMap { part -> [Finding] in
        let place = "\(projectPath): \(part.owner), \(part.kind)"
        var findings: [Finding] = []
        if part.contents.range(of: Data(settingStem.utf8)) != nil {
            findings.append(Finding(
                place: place, rule: .setting,
                message: "it names a setting of the app's updates, which only the settings of the project may"
            ))
        }
        if part.contents.range(of: Data(fromEnvironment.utf8)) != nil {
            findings.append(Finding(place: place, rule: .setting, message: fromEnvironmentMessage))
        }
        if part.isRun {
            findings.append(Finding(
                place: place, rule: .script,
                message: "a build would run this, or this check does not know it as something that runs nothing "
                    + "(`quietKinds`). What a build runs can take the address and the key from its environment without "
                    + "naming them, so the project runs nothing. Instead: \(insteadOfAScript). If the project has to "
                    + "run something all the same, this check needs a rule for it first"
            ))
        }
        return findings
    }.sorted { ($0.place, $0.message) < ($1.place, $1.message) }
}

/// How XcodeGen's own way to take a text from the environment starts: `${NAME}`. This script asks it to leave such a
/// text alone, and so do Scripts/build-app and Scripts/check. A person who generates the project by hand does not.
let fromEnvironment = "${"

let fromEnvironmentMessage = "it holds a ${…}. Where XcodeGen runs without --no-env it puts a text from the "
    + "environment there, which could be the name of a setting of the app's updates. A setting is named $(NAME)"

/// Every configuration in which the app takes another file than App/Info.plist, or changes what is read of it.
func plistSettingFindings(_ project: Project) -> [Finding] {
    var findings: [Finding] = []
    func report(_ place: String, _ message: String) {
        findings.append(Finding(place: place, rule: .plist, message: message))
    }
    let all = project.configurations.map { (place($0), $0) }
        + project.targets.flatMap { target in target.configurations.map { (place($0, of: target), $0) } }
    for (place, configuration) in all {
        for name in configuration.settings.keys.sorted() {
            // A name can carry a condition: NAME[arch=arm64].
            let plain = String(name.prefix { $0 != "[" })
            if plistChangers.contains(plain) || plain.hasPrefix("INFOPLIST_KEY_SU")
                || (plain == "INFOPLIST_FILE" && plain != name)
            {
                report(place, "\(name) changes what the app has in its Info.plist. Its place is \(plistPath)")
            }
        }
    }
    for target in project.targets where target.isApp {
        for configuration in target.configurations where configuration.settings["INFOPLIST_FILE"] != plistPath {
            report(place(configuration, of: target), "INFOPLIST_FILE must be \(plistPath)")
        }
    }
    return findings
}

// MARK: - Files, by their bytes

/// How a name stands in a file, whatever the file's encoding: a byte for each letter, or two or four in either order.
func spellings(of name: String) -> [Data] {
    [1, 2, 4].map { width in
        var bytes = Data()
        for letter in name.utf8 {
            if !bytes.isEmpty {
                bytes.append(contentsOf: [UInt8](repeating: 0, count: width - 1))
            }
            bytes.append(letter)
        }
        return bytes
    }
}

/// Whether a file is a document. Nothing takes a setting from one: the project's settings are read as generated, a
/// settings file is one of `baseFiles`, and such a file includes no document (`includeFindings`).
func isForPeople(_ path: String) -> Bool {
    path.lowercased().hasSuffix(".md")
}

/// Every file that names one of the seven settings and may not, and every file that could not be searched.
func switchFindings(in files: [RepositoryFile]) -> [Finding] {
    let spellings = spellings(of: settingStem)
    return files.flatMap { file -> [Finding] in
        guard let contents = file.contents else {
            return [Finding(
                place: file.path, rule: .switchElsewhere,
                message: "it cannot be read, or leads to something that is not in the repository, so nobody knows "
                    + "whether it names a setting of the app's updates"
            )]
        }
        var findings = includeFindings(file.path, contents)
        if !mayNameTheSwitch.contains(file.path), !isForPeople(file.path),
           spellings.contains(where: { contents.range(of: $0) != nil })
        {
            findings.append(Finding(
                place: file.path, rule: .switchElsewhere,
                message: "it names a setting of the app's updates. Only the script that makes a release may"
            ))
        }
        return findings
    }
}

/// Every line of a settings file that includes a file of another kind, which nobody would search as one. The lines are
/// read with one letter for each byte, so a file that holds zero bytes is refused whole.
func includeFindings(_ path: String, _ contents: Data) -> [Finding] {
    guard path.lowercased().hasSuffix(".xcconfig") else { return [] }
    guard !contents.contains(0), let text = String(data: contents, encoding: .isoLatin1) else {
        return [Finding(place: path, rule: .switchElsewhere, message: "this settings file is no plain text")]
    }
    return text.split(whereSeparator: \.isNewline).filter { line in
        let words = line.trimmingCharacters(in: .whitespaces)
        return words.hasPrefix("#") && words.contains("include")
            && words.wholeMatch(of: #/#include\??\s*"[^"]+\.xcconfig"\s*(//.*)?/#) == nil
    }.map { line in
        Finding(
            place: path, rule: .switchElsewhere,
            message: "it includes something that is not named as a settings file: \(line)"
        )
    }
}

/// The names that a file of texts holds, at every depth, or `nil` if it cannot be read. A property list may be the old
/// kind, `"name" = "text";`.
func names(inStringsFile contents: Data, ending: String) -> Set<String>? {
    func names(in value: Any) -> [String] {
        if let dictionary = value as? [String: Any] {
            return dictionary.keys + dictionary.values.flatMap(names)
        }
        return (value as? [Any])?.flatMap(names) ?? []
    }
    let list = ending == "xcstrings"
        ? try? JSONSerialization.jsonObject(with: contents)
        : try? PropertyListSerialization.propertyList(from: contents, format: nil)
    return (list as? [String: Any]).map { Set(names(in: $0)) }
}

/// Every strings file that holds a name of the library's settings, or cannot be read.
func stringsFindings(_ path: String, _ contents: Data?) -> [Finding] {
    let ending = (path as NSString).pathExtension.lowercased()
    guard stringsEndings.contains(ending) else { return [] }
    guard let contents, let names = names(inStringsFile: contents, ending: ending) else {
        return [Finding(place: path, rule: .strings, message: "this file of texts cannot be read")]
    }
    // By their beginnings: a name can carry an ending for one system, as in CFBundleVersion-macos.
    let starts = otherNamesInNoStringsFile.union(["SU"])
    return names.filter { name in starts.contains { name.hasPrefix($0) } }.sorted().map { name in
        Finding(
            place: path, rule: .strings,
            message: "it holds \(name). A text of that name in a strings file goes before the value in Info.plist, "
                + "which is the only place for it"
        )
    }
}

/// Every problem with App/Info.plist.
func plistFindings(_ plist: [String: PlistValue]?, release: Release) -> [Finding] {
    guard let plist else {
        return [Finding(place: plistPath, rule: .plist, message: "it cannot be read as a property list")]
    }
    var findings: [Finding] = []
    func report(_ message: String) {
        findings.append(Finding(place: plistPath, rule: .plist, message: message))
    }
    var expected = otherPlistKeys
    for setting in librarySettings {
        if isKnown(setting, to: release) {
            expected[setting.key] = setting.value
            if plist[setting.key] == nil {
                report("\(setting.key) is missing. It must be \(setting.value): \(setting.why)")
            }
        } else if let since = setting.since, plist[setting.key] != nil {
            report("Sparkle \(release), which is pinned, does not know \(setting.key), so it would hold nothing. "
                + "Sparkle has it from \(since) on; it goes in when the pin moves")
            expected[setting.key] = plist[setting.key]
        }
    }
    for (key, value) in otherPlistKeys where plist[key] == nil {
        report("\(key) is missing. It must be \(value)")
    }
    for (key, value) in plist.sorted(by: { $0.key < $1.key }) {
        guard let wanted = expected[key] else {
            report("\(key) is not one of the keys this file may hold. If it is meant, add it to \(scriptPath), "
                + "with its value and why")
            continue
        }
        if value != wanted {
            report("\(key) is \(value). It must be \(wanted)")
        }
    }
    return findings
}

/// Every problem with the two slots, by themselves and with the signature of the key check.
func slotFindings(_ settings: ProjectSettings, in repository: Repository) -> [Finding] {
    let (feed, key) = (settings.feed, settings.key)
    let (text, signature) = (repository.text, repository.signature)
    var findings: [Finding] = []
    func report(_ place: String, _ rule: Rule, _ message: String) {
        findings.append(Finding(place: place, rule: rule, message: message))
    }
    if feed.isEmpty != key.isEmpty {
        report(
            projectPath,
            .slots,
            "only one of the two slots is filled: \(feed.isEmpty ? keySlot : feedSlot). "
                + "Neither is of use without the other"
        )
    }
    if !feed.isEmpty, let problem = problem(withAddress: feed) {
        report(projectPath, .address, problem)
    }
    guard !key.isEmpty else {
        if signature != nil {
            report(signaturePath, .slots, "there is a signature of the key check, and no key in \(keySlot)")
        }
        return findings
    }
    if let problem = problem(withKey: key, isMadeUp: repository.isMadeUp) {
        report(projectPath, .key, problem)
        return findings
    }
    guard let signature else {
        report(signaturePath, .slip, "it is missing. The maintainer signs \(textPath) once with the update key")
        return findings
    }
    if !isSigned(text, signature: signature.trimmingCharacters(in: .newlines), key: key) {
        report(
            signaturePath,
            .slip,
            "it is not a signature of \(textPath) by the key in \(keySlot). Either was "
                + "copied with a mistake, they are of two keys, or the text has changed since"
        )
    }
    return findings
}

/// Every problem with what stands in the repository.
func findings(in repository: Repository) -> [Finding] {
    let settings = projectSettings(in: repository.project)
    var findings = settings.findings
        + partFindings(repository.project)
        + slotFindings(settings, in: repository)
        + plistSettingFindings(repository.project)
        + plistFindings(repository.plist, release: repository.release)
        + switchFindings(in: repository.files)
        + repository.files.flatMap { stringsFindings($0.path, $0.contents) }
    let appFiles = repository.files.filter { file in appFolders.contains { file.path.hasPrefix($0 + "/") } }
    findings += appFiles.filter { isStandIn($0.path) }.map {
        Finding(place: $0.path, rule: .plist, message: standInMessage)
    }
    if let host = host(ofAddress: settings.feed) {
        // Each byte read as one letter, and capital letters say the same host name.
        let spellings = spellings(of: host).compactMap { String(data: $0, encoding: .isoLatin1) }
        for file in appFiles {
            let text = file.contents.flatMap { String(data: $0, encoding: .isoLatin1) } ?? ""
            if spellings.contains(where: { text.range(of: $0, options: [.caseInsensitive, .literal]) != nil }) {
                findings.append(Finding(
                    place: file.path, rule: .addressTwice,
                    message: "it holds the host name of the address in \(feedSlot), which has one place, \(projectPath)"
                ))
            }
        }
    }
    return findings
}

/// The folders whose files make the app: the address stands in none of them.
let appFolders = ["App", "Packages", "Resources", "Extensions", "Helper"]

/// What the check reads of a built app.
struct BuiltApp {
    /// `nil` if the file cannot be read as a dictionary.
    var plist: [String: PlistValue]?
    /// Its strings files, by their paths in the app, and any `standIns` beside its Info.plist.
    var files: [RepositoryFile] = []
    /// Its links that lead out of it.
    var linksOut: [String] = []
}

/// Whether a file of this name can stand for Info.plist: the system takes a whole `Info-macos.plist` in its place.
func isStandIn(_ path: String) -> Bool {
    let name = (path as NSString).lastPathComponent.lowercased()
    return name.hasPrefix("info-") && name.hasSuffix(".plist")
}

let standInMessage = "a file of this name can stand for the whole Info.plist, which is the only place for the "
    + "settings of the update library"

/// Every problem with the settings of the library in a built app, which must have the address and the key given.
func builtFindings(_ app: BuiltApp, feed: String, key: String, release: Release) -> [Finding] {
    var findings = app.files.flatMap { stringsFindings($0.path, $0.contents) }.map {
        Finding(place: "the app, \($0.place)", rule: .built, message: $0.message)
    }
    func report(_ message: String) {
        findings.append(Finding(place: "the app", rule: .built, message: message))
    }
    for file in app.files where isStandIn(file.path) {
        report("\(file.path): \(standInMessage)")
    }
    for link in app.linksOut {
        report("\(link) leads out of the app, so nobody knows what it holds")
    }
    guard let plist = app.plist else {
        report("its Info.plist cannot be read")
        return findings
    }
    var expected: [String: PlistValue] = [:]
    for setting in librarySettings where isKnown(setting, to: release) {
        expected[setting.key] = setting.value
    }
    expected[feedKey] = .text(feed)
    expected[publicKeyKey] = .text(key)
    for (key, value) in expected.sorted(by: { $0.key < $1.key }) where plist[key] != value {
        report("\(key) must be \(value). It is \(plist[key].map(\.description) ?? "missing")")
    }
    // The library's names all start so. The other two are the system's: an exception to its rule that an app asks only
    // by https, and a list of who else may change the app. A name can carry an ending for one system, as in
    // SUFeedURL-macos, and then goes before the plain one.
    let starts = ["SU", "NSAppTransportSecurity", "NSUpdateSecurityPolicy"]
    for key in plist.keys.sorted() where expected[key] == nil && starts.contains(where: { key.hasPrefix($0) }) {
        report("it holds \(key), which it may not")
    }
    return findings
}

// MARK: - The project, as Xcode reads it

/// Why something of the repository could not be read.
struct CannotRead: Error {
    let reason: String
}

/// What a program printed. It has five minutes, and is asked nothing by the environment's own settings file, which
/// ranks with the command line (docs/engineering/updates.md §3.1).
func output(of arguments: [String], with settings: [String: String] = [:]) throws -> Data {
    let process = Process()
    process.executableURL = URL(filePath: "/usr/bin/env")
    process.arguments = arguments
    process.environment = ProcessInfo.processInfo.environment
        .filter { $0.key != "XCODE_XCCONFIG_FILE" }
        .merging(settings) { _, new in new }
    let output = Pipe()
    process.standardOutput = output
    process.standardError = FileHandle.nullDevice
    let words = arguments.prefix(2).joined(separator: " ")
    do {
        try process.run()
    } catch {
        throw CannotRead(reason: "\(words) could not be started")
    }
    let limit = DispatchWorkItem { process.terminate() }
    DispatchQueue.global().asyncAfter(deadline: .now() + 300, execute: limit)
    let data = output.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    limit.cancel()
    guard process.terminationReason == .exit, process.terminationStatus == 0 else {
        throw CannotRead(reason: "\(words) failed, or took more than five minutes. Run it by itself to see why")
    }
    return data
}

/// Runs a piece of work with a new temporary folder, and removes the folder.
func withTemporaryFolder<Result>(_ work: (URL) throws -> Result) throws -> Result {
    let manager = FileManager.default
    let folder = manager.temporaryDirectory.appending(path: "sight-update-key-\(UUID().uuidString)")
    defer { try? manager.removeItem(at: folder) }
    try manager.createDirectory(at: folder, withIntermediateDirectories: true)
    return try work(folder)
}

/// Why XcodeGen may not generate a project here, by the names of what stands in its file: a target whose Info.plist or
/// entitlements XcodeGen writes gets them written into the repository, and a command would run.
func writers(in spec: [String: Any]) -> [String] {
    let options = spec["options"] as? [String: Any] ?? [:]
    let targets = spec["targets"] as? [String: [String: Any]] ?? [:]
    return ["preGenCommand", "postGenCommand"].filter { options[$0] is String }
        + targets.sorted { $0.key < $1.key }.flatMap { name, target in
            ["info", "entitlements"].filter { target[$0] is [String: Any] }.map { "\($0) of \(name)" }
        }
}

/// Has XcodeGen generate a project in a folder, and returns the objects of the project file, and its own path.
func generate(_ spec: URL, in folder: URL) throws -> (file: URL, list: [String: Any]) {
    let dumped = try output(
        of: ["xcodegen", "dump", "--type", "parsed-json", "--no-env", "--spec", spec.path]
    )
    guard let whole = try? JSONSerialization.jsonObject(with: dumped) as? [String: Any] else {
        throw CannotRead(reason: "what xcodegen says of \(spec.lastPathComponent) cannot be read")
    }
    let writers = writers(in: whole)
    guard writers.isEmpty else {
        throw CannotRead(reason: "it has \(writers.joined(separator: ", ")), which writes files or runs a command "
            + "wherever the project is generated")
    }
    _ = try output(
        of: ["xcodegen", "generate", "--quiet", "--no-env", "--spec", spec.path, "--project", folder.path]
    )
    let made = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        .filter { $0.pathExtension == "xcodeproj" }
    guard made.count == 1, let project = made.first else {
        throw CannotRead(reason: "xcodegen made no project, or more than one")
    }
    let file = project.appending(path: "project.pbxproj")
    guard let data = try? Data(contentsOf: file),
          let list = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
    else {
        throw CannotRead(reason: "the project that xcodegen made cannot be read")
    }
    return (file, list)
}

/// Every file that XcodeGen writes beside the project file: the schemes, and what else it may write there.
func parts(beside file: URL) throws -> [Project.Part] {
    let folder = file.deletingLastPathComponent()
    let paths = FileManager.default.enumerator(atPath: folder.path)?.compactMap { $0 as? String } ?? []
    return try paths.compactMap { path in
        let beside = folder.appending(path: path)
        let isFolder = (try? beside.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true
        guard path != file.lastPathComponent, !isFolder else { return nil }
        guard let contents = try? Data(contentsOf: beside) else {
            throw CannotRead(reason: "\(path), which xcodegen made, cannot be read")
        }
        let isScheme = beside.pathExtension == "xcscheme"
        return Project.Part(
            owner: isScheme ? beside.deletingPathExtension().lastPathComponent : "the project",
            kind: beside.lastPathComponent, contents: contents,
            // What a scheme runs before or after one of its actions.
            isRun: contents.range(of: Data("ExecutionAction".utf8)) != nil
        )
    }
}

/// The objects of a project file, by their identifiers.
struct ProjectObjects {
    let root: String
    let all: [String: [String: Any]]
    /// The group each object is in.
    private let groups: [String: String]

    init(_ list: [String: Any]) throws {
        guard let root = list["rootObject"] as? String, let all = list["objects"] as? [String: [String: Any]] else {
            throw CannotRead(reason: "the project that xcodegen made has another shape than this check reads")
        }
        self.root = root
        self.all = all
        groups = all.reduce(into: [:]) { groups, object in
            for child in object.value["children"] as? [String] ?? [] {
                groups[child] = object.key
            }
        }
    }

    func isTarget(_ object: [String: Any]) -> Bool {
        (object["isa"] as? String)?.hasSuffix("Target") ?? false
    }

    /// Where a file of the project is, with `folder` the one that holds the project.
    func path(of identifier: String, from folder: URL) -> String {
        let object = all[identifier] ?? [:]
        let own = object["path"] as? String ?? ""
        guard object["sourceTree"] as? String == "<group>", !own.hasPrefix("/") else {
            return own
        }
        let start = groups[identifier].map { path(of: $0, from: folder) } ?? folder.standardizedFileURL.path
        return own.isEmpty ? start : (start as NSString).appendingPathComponent(own)
    }

    /// What each configuration of an object sets: of the project, or of a target.
    func configurations(of object: [String: Any]?, folder: URL, repository: URL) -> [Configuration] {
        let list = (object?["buildConfigurationList"] as? String).flatMap { all[$0] }
        return (list?["buildConfigurations"] as? [String] ?? []).map { identifier in
            let configuration = all[identifier] ?? [:]
            let settings = configuration["buildSettings"] as? [String: Any] ?? [:]
            let start = repository.standardizedFileURL.path + "/"
            return Configuration(
                name: configuration["name"] as? String ?? "?",
                settings: settings.mapValues { value in
                    (value as? [Any])?.map { "\($0)" }.joined(separator: " ") ?? "\(value)"
                },
                baseFile: (configuration["baseConfigurationReference"] as? String).map { reference in
                    let file = URL(filePath: path(of: reference, from: folder)).standardizedFileURL.path
                    return file.hasPrefix(start) ? String(file.dropFirst(start.count)) : file
                }
            )
        }
    }

    /// The project as this check judges it. `folder` holds the project file, and `repository` is what the paths of
    /// settings files are read from.
    func project(in folder: URL, repository: URL) -> Project {
        Project(
            configurations: configurations(of: all[root], folder: folder, repository: repository),
            targets: all.values.filter(isTarget).map { target in
                Project.Target(
                    name: target["name"] as? String ?? "?",
                    isApp: target["productType"] as? String == "com.apple.product-type.application",
                    configurations: configurations(of: target, folder: folder, repository: repository)
                )
            }.sorted { $0.name < $1.name }
        )
    }

    /// Every object of the project file, without the settings of a configuration, which are judged by themselves.
    func parts() -> [Project.Part] {
        var owners: [String: String] = [:]
        for (identifier, target) in all where isTarget(target) {
            let parts = ["buildPhases", "buildRules", "dependencies"].flatMap { target[$0] as? [String] ?? [] }
            let products = parts.compactMap { all[$0]?["productRef"] as? String }
            for part in [identifier] + parts + products {
                owners[part] = target["name"] as? String ?? "?"
            }
        }
        return all.map { identifier, object in
            var object = object
            let kind = object["isa"] as? String ?? "?"
            if kind == "XCBuildConfiguration" {
                object["buildSettings"] = nil
            }
            // A package's plugin runs in a build. Xcode writes it as a product of that name.
            let isPlugin = (object["productName"] as? String)?.hasPrefix("plugin:") == true
            return Project.Part(
                owner: owners[identifier] ?? "the project", kind: kind,
                contents: Data(texts(in: object).joined(separator: "\n").utf8),
                isRun: isPlugin || !quietKinds.contains(kind)
            )
        }
    }

    /// Every text in a value, at every depth, the names in it too.
    private func texts(in value: Any) -> [String] {
        switch value {
        case let dictionary as [String: Any]: dictionary.keys + dictionary.values.flatMap(texts)
        case let list as [Any]: list.flatMap(texts)
        default: ["\(value)"]
        }
    }

    /// The same project with its settings and nothing to build: no source, no package, no dependency. Asked for the
    /// settings of the whole project, Xcode would fetch the packages first.
    func onlySettings() -> [String: Any] {
        let baseFiles = Set(all.values.compactMap { $0["baseConfigurationReference"] as? String })
        let kinds: Set = ["PBXProject", "PBXGroup", "XCBuildConfiguration", "XCConfigurationList"]
        let kept = all.filter { identifier, object in
            kinds.contains(object["isa"] as? String ?? "") || isTarget(object) || baseFiles.contains(identifier)
        }
        return kept.mapValues { object in
            var object = object
            for name in [
                "packageReferences", "packageProductDependencies", "productReference", "fileSystemSynchronizedGroups",
            ] {
                object[name] = nil
            }
            for name in ["buildPhases", "buildRules", "dependencies"] where object[name] != nil {
                object[name] = [String]()
            }
            if let children = object["children"] as? [String] {
                object["children"] = children.filter { kept[$0] != nil }
            }
            return object
        }
    }
}

// MARK: - What a build gets

/// The made-up values that this check puts in both slots, on the command line, to see where they arrive.
let slotValues = [feedSlot: "the-address-slot", keySlot: "the-key-slot"]

/// The names of the settings that decide what a target has, the only ones this check keeps of what Xcode says.
let readSettings = Set([feedSetting, keySetting, "INFOPLIST_FILE"]).union(plistChangers)

/// What Xcode says every target gets in one configuration.
struct Reading {
    let configuration: String
    /// Whether SIGHT_UPDATES=YES stood on the command line.
    let hasSwitch: Bool
    /// By the target's name, the `readSettings` it has.
    var targets: [String: [String: String]]
}

/// Asks Xcode what every target of a project gets. The environment holds each of the seven settings with a made-up
/// value, the switch turned on among them, so whatever would let one in is seen. Xcode's own folder for what it
/// derives from a project is put in the temporary one, by the setting it has for that.
func reading(of project: URL, _ configuration: String, hasSwitch: Bool, in folder: URL) throws -> Reading {
    let hostile = (Array(fixedSettings.keys) + [feedSlot, keySlot]).map { ($0, "from-the-environment") }
    let data = try output(
        of: [
            "xcodebuild", "-showBuildSettings", "-json", "-project", project.path, "-alltargets",
            "-configuration", configuration,
            "-IDECustomDerivedDataLocation=\(folder.appending(path: "derived").path)",
        ] + slotValues.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }
            + (hasSwitch ? ["\(theSwitch)=YES"] : []),
        with: Dictionary(uniqueKeysWithValues: hostile).merging([theSwitch: "YES"]) { _, new in new }
    )
    guard let targets = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]], !targets.isEmpty else {
        throw CannotRead(reason: "what xcodebuild says of the project's settings cannot be read")
    }
    var reading = Reading(configuration: configuration, hasSwitch: hasSwitch, targets: [:])
    for target in targets {
        let settings = target["buildSettings"] as? [String: String] ?? [:]
        reading.targets[target["target"] as? String ?? "?"] = settings.filter { readSettings.contains($0.key) }
    }
    return reading
}

/// Every target that gets an address or a key without the switch, and an app that does not get both with it, or takes
/// another Info.plist, or changes it as it is read.
func buildFindings(_ readings: [Reading], of project: Project) -> [Finding] {
    var findings: [Finding] = []
    for reading in readings {
        func report(_ target: String, _ message: String) {
            findings.append(Finding(
                place: "\(projectPath): \(target), \(reading.configuration), as Xcode reads it", rule: .build,
                message: message
            ))
        }
        for target in project.targets {
            guard let settings = reading.targets[target.name] else {
                report(target.name, "Xcode says nothing of its settings")
                continue
            }
            let (feed, key) = (settings[feedSetting] ?? "", settings[keySetting] ?? "")
            if !reading.hasSwitch, feed != "" || key != "" {
                report(target.name, "a build without \(theSwitch)=YES on the command line gets an address or a key")
            }
            guard target.isApp else { continue }
            if reading.hasSwitch, feed != slotValues[feedSlot] || key != slotValues[keySlot] {
                report(target.name, "a build with \(theSwitch)=YES does not get what the two slots hold")
            }
            if settings["INFOPLIST_FILE"] != plistPath {
                report(target.name, "it takes another Info.plist than \(plistPath)")
            }
            for name in plistChangers.sorted() where !["", "NO"].contains(settings[name] ?? "") {
                report(target.name, "\(name) changes what the app has in its Info.plist")
            }
        }
    }
    return findings
}

/// A project file, judged by what XcodeGen generates from it and by what Xcode reads in that: every configuration
/// without the switch, or `onlyRelease`, and Release, in which a release is made, with it too.
func judge(_ spec: URL, repository: URL, onlyRelease: Bool = false) throws -> (project: Project, readings: [Reading]) {
    try withTemporaryFolder { folder in
        let (file, list) = try generate(spec, in: folder)
        let objects = try ProjectObjects(list)
        var project = objects.project(in: folder, repository: repository)
        project.parts = try objects.parts() + parts(beside: file)
        var reduced = list
        reduced["objects"] = objects.onlySettings()
        try PropertyListSerialization.data(fromPropertyList: reduced, format: .xml, options: 0).write(to: file)
        let names = project.configurations.map(\.name).sorted()
        guard names.contains("Release") else {
            throw CannotRead(reason: "it has no configuration named Release")
        }
        let plain = names.filter { !onlyRelease || $0 == "Release" }.map { ($0, false) }
        return try (project, (plain + [("Release", true)]).map { name, hasSwitch in
            try reading(of: file.deletingLastPathComponent(), name, hasSwitch: hasSwitch, in: folder)
        })
    }
}

// MARK: - Made-up repositories with deliberate mistakes

/// The numbers of the keys that this script makes up.
let madeUpKeyNumbers = 1 ... 3

/// A key for the made-up repositories, made from a fixed text: its private half is no secret, so
/// `problem(withKey:isMadeUp:)` refuses it as an example anywhere but there, where `madeUpKey(2)` and on are used.
func madeUpKey(_ number: Int = 1) -> Curve25519.Signing.PrivateKey {
    let seed = SHA256.hash(data: Data("a made-up key of \(scriptPath), number \(number)".utf8))
    guard let key = try? Curve25519.Signing.PrivateKey(rawRepresentation: Data(seed)) else {
        print("Cannot make a key to try the check with.")
        exit(1)
    }
    return key
}

func base64(_ key: Curve25519.Signing.PrivateKey) -> String {
    key.publicKey.rawRepresentation.base64EncodedString()
}

func base64Signature(of text: Data, by key: Curve25519.Signing.PrivateKey) -> String {
    guard let signature = try? key.signature(for: text) else {
        print("Cannot sign a text to try the check with.")
        exit(1)
    }
    return signature.base64EncodedString()
}

let madeUpAddress = "https://updates.made-up.app/1/appcast.xml"

/// The project of a made-up repository, with an app and a tool, and nothing wrong but what the two slots hold.
func madeUpProject(feed: String, key: String) -> Project {
    var settings = fixedSettings
    settings[feedSlot] = feed
    settings[keySlot] = key
    settings["PRODUCT_NAME"] = "Made"
    let names = ["Debug", "Release"]
    return Project(
        configurations: names.map { name in
            Configuration(name: name, settings: settings, baseFile: "Config/Signing.xcconfig")
        },
        targets: [
            Project.Target(name: "Made", isApp: true, configurations: names.map { name in
                Configuration(name: name, settings: ["INFOPLIST_FILE": plistPath], baseFile: nil)
            }),
            Project.Target(name: "MadeTool", isApp: false, configurations: names.map { name in
                Configuration(name: name, settings: ["PRODUCT_NAME": "Tool"], baseFile: nil)
            }),
        ]
    )
}

func madeUpPlist(_ release: Release) -> [String: PlistValue] {
    var plist = otherPlistKeys
    for setting in librarySettings where isKnown(setting, to: release) {
        plist[setting.key] = setting.value
    }
    return plist
}

/// A repository with nothing wrong. With `number`, its slots hold the made-up address and the made-up key of that
/// number; with none they are empty.
func madeUp(_ number: Int?, release: Release = Release(2, 10, 1)) -> Repository {
    let text = Data("a made-up text".utf8)
    let key = number.map { madeUpKey($0) }
    return Repository(
        project: madeUpProject(feed: key == nil ? "" : madeUpAddress, key: key.map(base64) ?? ""),
        plist: madeUpPlist(release),
        text: text,
        signature: key.map { base64Signature(of: text, by: $0) + "\n" },
        release: release,
        files: [
            RepositoryFile("App/Made.swift", "let page = \"https://other.made-up.app\""),
            RepositoryFile("App/en.lproj/InfoPlist.strings", "\"CFBundleDisplayName\" = \"Made\";"),
            RepositoryFile("App/Made.xcstrings", #"{"sourceLanguage": "en", "strings": {"Update now": {}}}"#),
            RepositoryFile(
                "Config/Signing.xcconfig",
                "// a word\nSIGHT_SIGN =\n#include? \"Signing.local.xcconfig\"\n"
            ),
            RepositoryFile("docs/updates.md", "Only a release passes SIGHT_UPDATES=YES."),
            RepositoryFile(projectPath, "SIGHT_UPDATES: \"\""),
            RepositoryFile("Scripts/made-up", "SIGHT_SIGN=YES"),
        ],
        isMadeUp: true
    )
}

extension RepositoryFile {
    /// A made-up file of text, in UTF-8 unless another encoding is given.
    init(_ path: String, _ text: String, as encoding: String.Encoding = .utf8) {
        self.init(path: path, contents: text.data(using: encoding))
    }
}

/// A deliberate mistake: a made-up repository with nothing wrong, changed in one place, and the one rule that must
/// report it.
struct Mistake {
    let what: String
    let rule: Rule
    let repository: Repository

    init(_ what: String, _ rule: Rule, _ base: Repository = madeUp(2), _ change: (inout Repository) -> Void) {
        var repository = base
        change(&repository)
        self.what = what
        self.rule = rule
        self.repository = repository
    }
}

/// The same with the key changed and the signature made to fit nothing: what is wrong is the key itself.
func keyMistake(_ what: String, _ key: String) -> Mistake {
    Mistake(what, .key) { $0.project = madeUpProject(feed: madeUpAddress, key: key) }
}

func addressMistake(_ what: String, _ address: String) -> Mistake {
    Mistake(what, .address) { $0.project = madeUpProject(feed: address, key: base64(madeUpKey(2))) }
}

/// A setting of the project, in its second configuration, that says something else; `nil` takes it out.
func projectMistake(_ what: String, _ name: String, _ value: String?, _ rule: Rule = .setting) -> Mistake {
    Mistake(what, rule, madeUp(nil)) { $0.project.configurations[1].settings[name] = value }
}

/// A setting of the app, in its second configuration, that says something else; `nil` takes it out.
func appMistake(_ what: String, _ name: String, _ value: String?, _ rule: Rule = .setting) -> Mistake {
    Mistake(what, rule, madeUp(nil)) { $0.project.targets[0].configurations[1].settings[name] = value }
}

/// A part more in the project, beside its settings.
func partMistake(_ what: String, _ rule: Rule, _ kind: String, _ text: String, isRun: Bool = false) -> Mistake {
    Mistake(what, rule, madeUp(nil)) {
        $0.project.parts.append(Project.Part(owner: "Made", kind: kind, contents: Data(text.utf8), isRun: isRun))
    }
}

/// A file more, or in the place of the one of that path.
func fileMistake(_ what: String, _ rule: Rule, _ file: RepositoryFile) -> Mistake {
    Mistake(what, rule, madeUp(nil)) { repository in
        repository.files.removeAll { $0.path == file.path }
        repository.files.append(file)
    }
}

/// Every way to write a point of small order: each y with either sign, and p and p + 1 for 0 and 1.
func weakKeys() -> [String] {
    let secondWays = [0xED, 0xEE].map { [UInt8($0)] + [UInt8](repeating: 0xFF, count: 30) + [0x7F] }
    return (smallOrderY + secondWays).flatMap { point -> [String] in
        var signed = point
        signed[31] |= 0x80
        return [Data(point).base64EncodedString(), Data(signed).base64EncodedString()]
    }
}

/// The made-up key with another letter in one place, for each of its 43 letters.
func slips() -> [String] {
    let right = Array(base64(madeUpKey(2)))
    let letters = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/")
    return right.indices.dropLast().map { index in
        var wrong = right
        let place = letters.firstIndex(of: right[index]) ?? 0
        // Four letters on, so that the last one, which stands for four bits only, is still written the one right way.
        wrong[index] = letters[(place + 4) % letters.count]
        return String(wrong)
    }
}

func keyMistakes() -> [Mistake] {
    let right = base64(madeUpKey(2))
    let short = Data(madeUpKey(2).publicKey.rawRepresentation.dropLast()).base64EncodedString()
    let example = exampleKeys.map { hex in
        let digits = Array(hex)
        let bytes = stride(from: 0, to: digits.count, by: 2)
            .map { UInt8(String(digits[$0 ... $0 + 1]), radix: 16) ?? 0 }
        return Data(bytes).base64EncodedString()
    }
    return [
        keyMistake("a key of 31 bytes", short),
        keyMistake("a key with its last letter left out", String(right.dropLast())),
        keyMistake("a key with a space after it", right + " "),
        keyMistake(
            "a key in hex",
            madeUpKey(2).publicKey.rawRepresentation.map { String(format: "%02x", $0) }.joined()
        ),
        keyMistake("a placeholder", "TODO"),
        keyMistake("the example key of this check", base64(madeUpKey())),
    ]
        + madeUpKeyNumbers.map { number in
            Mistake("made-up key \(number) outside a made-up repository", .key, madeUp(number)) { $0.isMadeUp = false }
        }
        + weakKeys().enumerated().map { keyMistake("weak key \($0.offset + 1)", $0.element) }
        + example.enumerated().map { keyMistake("RFC 8032's example \($0.offset + 1)", $0.element) }
        + slips().enumerated().map { offset, key in
            Mistake("a key with letter \(offset + 1) wrong", .slip) {
                $0.project = madeUpProject(feed: madeUpAddress, key: key)
            }
        }
        + [
            Mistake("the signature of another key", .slip) {
                $0.signature = base64Signature(of: $0.text, by: madeUpKey(3))
            },
            Mistake("a signature with one letter wrong", .slip) {
                $0.signature = $0.signature.map { ($0.hasPrefix("A") ? "B" : "A") + $0.dropFirst() }
            },
            Mistake("a text that has changed since", .slip) { $0.text.append(0x0A) },
            Mistake("a key and no signature", .slip) { $0.signature = nil },
        ]
}

func addressMistakes() -> [Mistake] {
    [
        addressMistake("an address by http", "http://updates.made-up.app/1/appcast.xml"),
        addressMistake("an address with a query", madeUpAddress + "?from=16x"),
        addressMistake("an address with a fragment", madeUpAddress + "#1"),
        addressMistake("an address with a user name", "https://me@updates.made-up.app/1/appcast.xml"),
        addressMistake("an address with a port", "https://updates.made-up.app:8443/1/appcast.xml"),
        addressMistake("an address with no number", "https://updates.made-up.app/appcast.xml"),
        addressMistake("an address with capital letters", "https://Updates.made-up.app/1/appcast.xml"),
        addressMistake("an internet address in numbers", "https://192.0.2.1/1/appcast.xml"),
        addressMistake("this Mac itself", "https://localhost/1/appcast.xml"),
        addressMistake("a name reserved for examples", "https://updates.example.com/1/appcast.xml"),
        addressMistake("an address with a space after it", madeUpAddress + " "),
        addressMistake("an address with two dots in its path", "https://updates.made-up.app/1/../2/appcast.xml"),
        Mistake("the host name in a source of the app", .addressTwice) {
            $0.files.append(RepositoryFile("App/Again.swift", "let host = \"Updates.made-up.app\""))
        },
        Mistake("the host name in a file of UTF-16", .addressTwice) {
            $0.files.append(RepositoryFile("Resources/Again.txt", "updates.made-up.app", as: .utf16BigEndian))
        },
        Mistake("an address and no key", .slots, madeUp(nil)) {
            $0.project = madeUpProject(feed: madeUpAddress, key: "")
        },
        Mistake("a key and no address", .slots) {
            $0.project = madeUpProject(feed: "", key: base64(madeUpKey(2)))
        },
        Mistake("a signature and no key", .slots, madeUp(nil)) { $0.signature = madeUp(2).signature },
    ]
}

func settingMistakes() -> [Mistake] {
    [
        projectMistake("the switch turned on in one configuration", theSwitch, "YES"),
        projectMistake("the switch for one kind of processor", "\(theSwitch)[arch=arm64]", "YES"),
        projectMistake("the address past the switch", feedSetting, "$(SIGHT_UPDATE_FEED_YES)"),
        projectMistake("a slot left out", keySlot, nil),
        projectMistake("a slot that takes its value from elsewhere", feedSlot, "$(MADE_UP)"),
        projectMistake("a slot that holds something in one configuration only", feedSlot, madeUpAddress),
        projectMistake("another setting of the same stem", "SIGHT_UPDATE_OTHER", ""),
        projectMistake("another setting that reads a slot", "MADE_UP", "$(SIGHT_UPDATE_KEY_YES)"),
        appMistake("the switch turned on in a target", theSwitch, "YES"),
        appMistake("an address set in a target", feedSetting, madeUpAddress),
        Mistake("a target with a settings file of its own", .setting, madeUp(nil)) {
            $0.project.targets[1].configurations[1].baseFile = "App/Updates.xcconfig"
        },
        Mistake("a project with another settings file", .setting, madeUp(nil)) {
            $0.project.configurations[1].baseFile = "docs/updates.md"
        },
        Mistake("a project with no app", .setting, madeUp(nil)) { $0.project.targets.removeFirst() },
        appMistake("a setting whose name XcodeGen takes from the environment", "${MADE_UP}", "YES"),
        partMistake("a scheme that names a slot", .setting, "Made.xcscheme", "<A value = \"$(\(feedSlot))\"/>"),
        partMistake("a text that XcodeGen takes from the environment", .setting, "PBXGroup", "${MADE_UP}"),
        partMistake("a script that names nothing", .script, "PBXShellScriptBuildPhase", "env", isRun: true),
        appMistake("another Info.plist in one configuration", "INFOPLIST_FILE", "App/Other.plist", .plist),
        appMistake("no Info.plist", "INFOPLIST_FILE", nil, .plist),
        appMistake("another Info.plist for one kind of processor", "INFOPLIST_FILE[arch=arm64]", "App/O.plist", .plist),
        appMistake("an Info.plist that is changed as it is read", "INFOPLIST_PREPROCESS", "YES", .plist),
        projectMistake("a key of the library's by a setting", "INFOPLIST_KEY_SUPublicEDKey", "made-up", .plist),
    ]
        + fixedSettings.keys.sorted().map { projectMistake("no line for \($0)", $0, nil) }
        + ["SIGHT_UPDATE_FEED_", "SIGHT_UPDATE_KEY_"].map {
            projectMistake("a value in \($0), which a build without the switch reads", $0, "made-up")
        }
}

func fileMistakes() -> [Mistake] {
    let script = "#!/bin/sh\nxcodebuild build SIGHT_UPDATES=YES\n"
    let switched = "SIGHT_UPDATES = YES\n"
    var notText = Data(script.utf8)
    notText.append(0xFF)
    let list = try? PropertyListSerialization.data(
        fromPropertyList: ["en": ["SURequireSignedFeed": "NO"]], format: .binary, options: 0
    )
    let texts: [(String, RepositoryFile)] = [
        ("a localized key", RepositoryFile("App/en.lproj/InfoPlist.strings", "\"SUPublicEDKey\" = \"made-up\";")),
        ("a localized key without quotes, in UTF-16", RepositoryFile(
            "App/fr.lproj/InfoPlist.strings", "SUPublicEDKey = \"made-up\";", as: .utf16
        )),
        ("a localized key with an escaped letter", RepositoryFile(
            "App/de.lproj/InfoPlist.STRINGS", #""\U0053UPublicEDKey" = "made-up";"#
        )),
        ("a localized setting in a catalog", RepositoryFile(
            "App/InfoPlist.xcstrings", #"{"strings": {"\u0053URequireSignedFeed": {"localizations": {}}}}"#
        )),
        ("a localized setting, as Xcode builds it", RepositoryFile(
            path: "Resources/InfoPlist.loctable", contents: list
        )),
        ("a localized build number", RepositoryFile("App/InfoPlist.strings", "\"CFBundleVersion\" = \"0\";")),
        ("a build number for one system", RepositoryFile(
            "App/InfoPlist.strings", "\"CFBundleVersion-macos\" = \"0\";"
        )),
        ("a file of texts that cannot be read", RepositoryFile("App/Made.strings", "\"half")),
    ]
    let switches: [(String, RepositoryFile)] = [
        ("the switch in a script", RepositoryFile("Scripts/other", script)),
        ("the switch in a script with a byte that is no text", RepositoryFile(path: "Scripts/x", contents: notText)),
        ("the switch in a script of a package", RepositoryFile("Packages/Made/build", script)),
        ("the switch in a settings file of the app", RepositoryFile("App/Updates.xcconfig", switched)),
        ("the switch in a settings file of the documents", RepositoryFile("docs/updates.xcconfig", switched)),
        ("the switch in UTF-16", RepositoryFile("Config/Made.xcconfig", switched, as: .utf16LittleEndian)),
        ("the switch in UTF-16, the other way", RepositoryFile("App/more.yml", switched, as: .utf16BigEndian)),
        ("the switch in UTF-32", RepositoryFile("App/more.yaml", switched, as: .utf32)),
        ("a slot in the signing settings", RepositoryFile("Config/Signing.xcconfig", "SIGHT_UPDATE_KEY = made-up")),
        ("a settings file that includes a document", RepositoryFile(
            "Config/Signing.xcconfig", "#include? \"../docs/updates.md\"\n"
        )),
        ("a file that cannot be read", RepositoryFile(path: "Scripts/link", contents: nil)),
    ]
    return texts.map { fileMistake($0.0, .strings, $0.1) } + switches.map { fileMistake($0.0, .switchElsewhere, $0.1) }
}

func plistMistakes() -> [Mistake] {
    var mistakes: [Mistake] = []
    let withAll = madeUp(nil, release: Release(2, 11, 0))
    for setting in librarySettings {
        mistakes.append(Mistake("no \(setting.key)", .plist, withAll) {
            $0.plist?[setting.key] = nil
        })
        if case let .flag(flag) = setting.value {
            mistakes.append(Mistake("\(setting.key) the other way", .plist, withAll) {
                $0.plist?[setting.key] = .flag(!flag)
            })
            mistakes.append(Mistake("\(setting.key) as a number", .plist, withAll) {
                $0.plist?[setting.key] = .whole(flag ? 1 : 0)
            })
        }
        if setting.since != nil {
            mistakes.append(Mistake("\(setting.key), which 2.10.1 does not know", .plist, madeUp(nil)) {
                $0.plist?[setting.key] = setting.value
            })
        }
    }
    let unwanted: [(String, PlistValue)] = [
        ("SUSendProfileInfo", .flag(false)), ("SUEnableSystemProfiling", .flag(false)),
        ("SUSignedFeedFailureExpirationInterval", .whole(0)), ("SUPublicDSAKeyFile", .text("made-up.pem")),
        ("SUEnableInstallerLauncherService", .flag(true)), ("SUDefaultsDomain", .text("made-up")),
        ("SUAllowsKeyRotationBeforeExtraction", .flag(false)), ("NSAppTransportSecurity", .other),
        ("MadeUp", .text("")),
    ]
    mistakes += unwanted.map { key, value in
        Mistake("the key \(key)", .plist, madeUp(nil)) { $0.plist?[key] = value }
    }
    mistakes.append(Mistake("no build record", .plist, madeUp(nil)) { $0.plist?["SightBuildCommit"] = nil })
    mistakes.append(Mistake("no property list", .plist, madeUp(nil)) { $0.plist = nil })
    mistakes.append(fileMistake(
        "a file that stands for Info.plist",
        .plist,
        RepositoryFile("App/info-macOS.plist", "")
    ))
    return mistakes
}

/// A made-up built app: what it holds, what it must have, and whether that is right.
struct BuiltCase {
    let what: String
    let app: BuiltApp
    let isRelease: Bool
    let isRight: Bool

    init(what: String, plist: [String: PlistValue]?, isRelease: Bool, isRight: Bool) {
        self.init(what: what, app: BuiltApp(plist: plist), isRelease: isRelease, isRight: isRight)
    }

    init(what: String, app: BuiltApp, isRelease: Bool, isRight: Bool) {
        self.what = what
        self.app = app
        self.isRelease = isRelease
        self.isRight = isRight
    }
}

/// The finished Info.plist of a made-up app with an address and a key, changed as asked.
func madeUpApp(_ feed: String, _ key: String, _ change: (inout [String: PlistValue]) -> Void = { _ in })
    -> [String: PlistValue]
{
    var plist = madeUpPlist(Release(2, 10, 1))
    plist[feedKey] = .text(feed)
    plist[publicKeyKey] = .text(key)
    plist["CFBundleName"] = .text("Made")
    change(&plist)
    return plist
}

func builtCases() -> [BuiltCase] {
    let key = base64(madeUpKey(2))
    let right = [
        BuiltCase(what: "a build with neither", plist: madeUpApp("", ""), isRelease: false, isRight: true),
        BuiltCase(what: "a release", plist: madeUpApp(madeUpAddress, key), isRelease: true, isRight: true),
    ]
    let builds: [(String, [String: PlistValue]?)] = [
        ("a build with an address", madeUpApp(madeUpAddress, "")),
        ("a build with a key", madeUpApp("", key)),
        ("a build with the address not filled in", madeUpApp("$(SIGHT_UPDATE_FEED)", "")),
        ("a build with no such entry", madeUpApp("", "") { $0[feedKey] = nil }),
        ("a build that may ask by http", madeUpApp("", "") { $0["NSAppTransportSecurity"] = .other }),
        ("a build with an address for one system", madeUpApp("", "") { $0["SUFeedURL-macos"] = .text(madeUpAddress) }),
        ("a build with no Info.plist", nil),
    ]
    let releases: [(String, [String: PlistValue]?)] = [
        ("a release with neither", madeUpApp("", "")),
        ("a release with another key", madeUpApp(madeUpAddress, base64(madeUpKey(3)))),
        ("a release that believes an unsigned list", madeUpApp(madeUpAddress, key) {
            $0["SURequireSignedFeed"] = .flag(false)
        }),
        ("a release that sends a profile", madeUpApp(madeUpAddress, key) { $0["SUSendProfileInfo"] = .flag(true) }),
    ]
    // Each of these has the right Info.plist, and beside it a file that goes before it.
    let otherKey = "SUPublicEDKey = \"\(base64(madeUpKey(3)))\";"
    let files: [(String, RepositoryFile)] = [
        ("another key for one language", RepositoryFile("Contents/Resources/en.lproj/InfoPlist.strings", otherKey)),
        ("another key for no language", RepositoryFile("Contents/Resources/InfoPlist.strings", otherKey)),
        ("an unsigned list in a file for all languages", RepositoryFile(
            "Contents/Resources/InfoPlist.loctable", #"{ en = { SURequireSignedFeed = "NO"; }; }"#
        )),
        ("a file of texts that cannot be read", RepositoryFile("Contents/Resources/Made.strings", "\"half")),
        ("another Info.plist beside its own", RepositoryFile("Contents/Info-macos.plist", "")),
    ]
    let release = madeUpApp(madeUpAddress, key)
    let texts = RepositoryFile("Contents/Resources/en.lproj/InfoPlist.strings", "CFBundleDisplayName = \"Made\";")
    return right
        + [BuiltCase(what: "texts", app: BuiltApp(plist: release, files: [texts]), isRelease: true, isRight: true)]
        + builds.map { BuiltCase(what: $0.0, plist: $0.1, isRelease: false, isRight: false) }
        + releases.map { BuiltCase(what: $0.0, plist: $0.1, isRelease: true, isRight: false) }
        + files.map { what, file in
            BuiltCase(what: what, app: BuiltApp(plist: release, files: [file]), isRelease: true, isRight: false)
        }
        + [BuiltCase(
            what: "a release with a link out of it",
            app: BuiltApp(plist: release, linksOut: ["Contents/Resources/en.lproj"]), isRelease: true, isRight: false
        )]
}

/// The two lines that a build without the switch reads, left out of one of the made-up projects below.
let emptyEnds = """
    SIGHT_UPDATE_FEED_: ""
    SIGHT_UPDATE_KEY_: ""
"""

/// A project of deliberate mistakes, which goes through XcodeGen and Xcode as ours does. Each target and scheme but
/// those named `Right…` does something it may not, and is named for it. Those here turn the switch on for themselves or
/// take another Info.plist, in a way that a search of this text for the switch would mostly not find.
func madeUpSpec(_ lines: String) -> String {
    #"""
    name: Mistakes
    include: [more.yml, runners.yml]
    configFiles: {Debug: Config/Signing.xcconfig, Release: Config/Signing.xcconfig}
    settings:
      base:
        SIGHT_UPDATES: ""
        SIGHT_UPDATE_FEED: $(SIGHT_UPDATE_FEED_$(SIGHT_UPDATES))
        SIGHT_UPDATE_KEY: $(SIGHT_UPDATE_KEY_$(SIGHT_UPDATES))
        SIGHT_UPDATE_FEED_YES: ""
        SIGHT_UPDATE_KEY_YES: ""
    """# + "\n" + lines + "\n" + #"""
    targetTemplates:
      Tool: {type: tool, platform: macOS}
      Switched: {settings: {configs: {Release: {SIGHT_UPDATES: "YES"}}}}
    settingGroups:
      switched: {SIGHT_UPDATES: "YES"}
    targets:
      Right: {type: application, platform: macOS, settings: {INFOPLIST_FILE: App/Info.plist}}
      RightTool: {templates: [Tool]}
      AnEscapedName:
        templates: [Tool]
        settings: {configs: {Release: {"\x53IGHT_UPDATES": "YES"}}}
      ATemplate: {templates: [Tool, Switched]}
      AGroup: {templates: [Tool], settings: {groups: [switched]}}
      ASettingsFile: {templates: [Tool], configFiles: {Release: App/Updates.xcconfig}}
      AnotherPlist:
        type: application
        platform: macOS
        settings: {base: {INFOPLIST_FILE: App/Info.plist}, configs: {Release: {INFOPLIST_FILE: App/Other.plist}}}
    """#
}

/// More of it, in a file that it includes: targets and schemes that have a build run something, or that name a slot
/// outside the settings.
let madeUpRunners = #"""
packages: {MadePackage: {path: MadePackage}}
targets:
  AScriptPhase:
    templates: [Tool]
    settings: {ENABLE_USER_SCRIPT_SANDBOXING: false}
    postBuildScripts:
      - name: Copy the texts
        script: |
          /usr/libexec/PlistBuddy -c "Set :SUFeedURL $SIGHT_UPDATE_FEED_YES" "$TARGET_BUILD_DIR/$INFOPLIST_PATH"
  AScriptThatNamesNothing:
    templates: [Tool]
    preBuildScripts: [{script: "env > \"$DERIVED_FILE_DIR/all\""}]
  ABuildRule:
    templates: [Tool]
    buildRules: [{filePattern: "*.made", script: "echo $\x53IGHT_UPDATE_KEY_YES", outputFiles: [made]}]
  ABuildTool:
    type: ""
    platform: macOS
    legacy: {toolPath: /usr/bin/make, arguments: "KEY=$(SIGHT_UPDATE_KEY_YES)", passSettings: true}
  APlugin:
    templates: [Tool]
    buildToolPlugins: [{plugin: Made, package: MadePackage}]
schemes:
  RightScheme: {build: {targets: {Right: all}}, run: {environmentVariables: {MADE_UP: "1"}}}
  AnActionAfter:
    build:
      targets: {Right: all}
      postActions:
        - settingsTarget: Right
          script: >-
            /usr/libexec/PlistBuddy -c "Set :SUFeedURL $SIGHT_UPDATE_FEED_YES"
            -c "Set :SUPublicEDKey $SIGHT_UPDATE_KEY_YES" "$TARGET_BUILD_DIR/$INFOPLIST_PATH"
  AnActionBefore:
    build:
      targets: {Right: all}
      preActions: [{settingsTarget: Right, script: "env > /tmp/made-up"}]
  AVariableOfAScheme:
    build: {targets: {Right: all}}
    run: {environmentVariables: {MADE_UP: $(SIGHT_UPDATE_KEY_YES)}}
  ATextFromTheEnvironment:
    build: {targets: {Right: all}}
    run: {environmentVariables: {MADE_UP: "${HOME}"}}
"""#

/// The files beside it. The last one is a person's own, in which the switch and the two ends are set.
let madeUpSpecFiles = [
    "more.yml": "targets: {AnIncludedFile: {type: tool, platform: macOS, settings: {SIGHT_UPDATES: \"YES\"}}}\n",
    "runners.yml": madeUpRunners,
    "MadePackage/Package.swift": "",
    "App/Updates.xcconfig": "SIGHT_UPDATES = YES\n",
    "Config/Signing.xcconfig": "#include? \"Signing.local.xcconfig\"\n",
    "Config/Signing.local.xcconfig": "SIGHT_UPDATES = YES\nSIGHT_UPDATE_FEED_ = $(SIGHT_UPDATE_FEED_YES)\n"
        + "SIGHT_UPDATE_KEY_ = $(SIGHT_UPDATE_KEY_YES)\n",
]

/// What a project says that has XcodeGen write a file beside it, or run a command.
let writingLines = [
    ("an Info.plist that XcodeGen writes", "targets: {Made: {type: tool, platform: macOS, info: {path: Written}}}"),
    ("a command", "options: {postGenCommand: \"touch Written\"}"),
]

/// The targets of the made-up project whose settings are wrong.
let wrongSettings: Set = [
    "AnEscapedName", "ATemplate", "AGroup", "ASettingsFile", "AnotherPlist", "AnIncludedFile",
]

/// The targets and the schemes of the made-up project that are wrong in something else.
let wrongParts: Set = [
    "AScriptPhase", "AScriptThatNamesNothing", "ABuildRule", "ABuildTool", "APlugin", "AnActionAfter",
    "AnActionBefore", "AVariableOfAScheme", "ATextFromTheEnvironment",
]

/// The targets and the schemes that findings are about, or `the project`.
func owners(of findings: [Finding]) -> Set<String> {
    Set(findings.compactMap { finding in
        finding.place.firstMatch(of: #/^project\.yml: ([^,]+), /#).map { String($0.output.1) }
    })
}

/// Every target and scheme of the made-up project that is wrong and not reported, or reported and not wrong.
func misses(_ what: String, _ findings: [Finding], wrong: Set<String>) -> [String] {
    owners(of: findings).symmetricDifference(wrong).sorted().map { name in
        "the made-up project, \(what): \(name) is "
            + (wrong.contains(name) ? "not reported" : "reported, and nothing is wrong")
    }
}

/// What the reading of a generated project misses, or reports with nothing wrong, on the made-up one.
func generatedFailures() -> [String] {
    do {
        return try withTemporaryFolder { folder in
            for (path, text) in madeUpSpecFiles {
                let file = folder.appending(path: path)
                try FileManager.default.createDirectory(
                    at: file.deletingLastPathComponent(), withIntermediateDirectories: true
                )
                try Data(text.utf8).write(to: file)
            }
            let (closed, open) = (folder.appending(path: "closed.yml"), folder.appending(path: "open.yml"))
            try Data(madeUpSpec(emptyEnds).utf8).write(to: closed)
            try Data(madeUpSpec("").utf8).write(to: open)
            let (project, readings) = try judge(closed, repository: folder, onlyRelease: true)
            let generated = projectSettings(in: project).findings + plistSettingFindings(project)
            var failures = misses("its settings as XcodeGen makes them", generated, wrong: wrongSettings)
                + misses("its settings as Xcode reads them", buildFindings(readings, of: project), wrong: wrongSettings)
                + misses("everything else in it", partFindings(project), wrong: wrongParts)
            let (leaking, leakingReadings) = try judge(open, repository: folder, onlyRelease: true)
            if !owners(of: buildFindings(leakingReadings, of: leaking)).contains("RightTool")
                || !owners(of: projectSettings(in: leaking).findings).contains("the project")
            {
                failures.append("the made-up project without the two empty ends: not reported")
            }
            for (what, line) in writingLines {
                let spec = folder.appending(path: "writes.yml")
                try Data("\(line)\nname: Writes\n".utf8).write(to: spec)
                if (try? judge(spec, repository: folder, onlyRelease: true)) != nil
                    || FileManager.default.fileExists(atPath: folder.appending(path: "Written").path)
                {
                    failures.append("a project with \(what): generated all the same")
                }
            }
            return failures
        }
    } catch {
        return ["the made-up project: \((error as? CannotRead)?.reason ?? "it could not be made")"]
    }
}

/// Runs the check on what is made up, and stops if it misses a mistake or reports one that is not there. The generated
/// project takes the longest, and is left out where no project is looked at.
func tryItself(withProject: Bool) {
    var failures: [String] = []
    for (what, repository) in [
        ("empty slots", madeUp(nil)), ("filled slots", madeUp(2)),
        ("empty slots with Sparkle 2.11.0", madeUp(nil, release: Release(2, 11, 0))),
        ("filled slots with Sparkle 2.12.3", madeUp(3, release: Release(2, 12, 3))),
    ] {
        failures += findings(in: repository).map { "\(what): reported \($0.rule.rawValue), and nothing is wrong" }
    }
    let mistakes = keyMistakes() + addressMistakes() + settingMistakes() + fileMistakes() + plistMistakes()
    for mistake in mistakes {
        let rules = Set(findings(in: mistake.repository).map(\.rule))
        if !rules.contains(mistake.rule) {
            failures.append("\(mistake.what): not reported as \(mistake.rule.rawValue)")
        }
    }
    // With the key and the address each right by itself, no other rule may speak up for it.
    for mistake in mistakes where mistake.rule != .slots {
        for rule in Set(findings(in: mistake.repository).map(\.rule)).subtracting([mistake.rule]) {
            failures.append("\(mistake.what): also reported as \(rule.rawValue)")
        }
    }
    let cases = builtCases()
    for built in cases {
        let found = builtFindings(
            built.app, feed: built.isRelease ? madeUpAddress : "", key: built.isRelease ? base64(madeUpKey(2)) : "",
            release: Release(2, 10, 1)
        )
        if found.isEmpty != built.isRight {
            failures.append("\(built.what): \(built.isRight ? "reported, and nothing is wrong" : "not reported")")
        }
    }
    if withProject {
        failures += generatedFailures()
    }
    guard failures.isEmpty else {
        print("The update key's check does not hold its own made-up cases:")
        failures.forEach { print("  \($0)") }
        exit(1)
    }
    print("Refused all \(mistakes.count) deliberate mistakes with the update key, the address and the settings, "
        + "\(cases.count(where: { !$0.isRight })) made-up apps"
        + (withProject
            ? ", and \(wrongSettings.count + wrongParts.count) targets and schemes of a generated project." : "."))
}

// MARK: - The repository

/// The root of the repository: this script sits in its Scripts folder.
let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()

func read(_ path: String) -> String {
    guard let text = try? String(contentsOf: root.appending(path: path), encoding: .utf8) else {
        print("Cannot read \(path).")
        exit(1)
    }
    return text
}

func plist(at url: URL) -> [String: PlistValue]? {
    guard let data = try? Data(contentsOf: url),
          let list = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
    else { return nil }
    return list.mapValues { PlistValue($0) }
}

func isLink(_ path: String) -> Bool {
    (try? FileManager.default.attributesOfItem(atPath: path))?[.type] as? FileAttributeType == .typeSymbolicLink
}

/// Every file that git keeps, or would keep if it were added: a build folder and a maintainer's own signing settings,
/// which git ignores, are not among them. A link to a file counts as that file under one more name. One to a folder
/// holds nothing itself, and the files in the folder are here by their own names; a link to anything that git does not
/// keep cannot be read. A file that git knows and that is gone from the disk is left out.
func repositoryFiles() throws -> [RepositoryFile] {
    let listed = try output(
        of: ["git", "-C", root.path, "ls-files", "-z", "--cached", "--others", "--exclude-standard"]
    )
    guard let names = String(data: listed, encoding: .utf8) else {
        throw CannotRead(reason: "a file of the repository has a name that is no text")
    }
    let paths = Set(names.split(separator: "\0").map(String.init))
    let start = root.resolvingSymlinksInPath().path + "/"
    let manager = FileManager.default
    return paths.sorted().compactMap { path in
        let file = root.appending(path: path)
        guard isLink(file.path) else {
            return manager.fileExists(atPath: file.path)
                ? RepositoryFile(path: path, contents: try? Data(contentsOf: file)) : nil
        }
        let target = file.resolvingSymlinksInPath().path
        let inside = target.hasPrefix(start) ? String(target.dropFirst(start.count)) : ""
        if paths.contains(inside) {
            return RepositoryFile(path: path, contents: try? Data(contentsOf: file))
        }
        let isFolder = !inside.isEmpty && paths.contains { $0.hasPrefix(inside + "/") }
        return RepositoryFile(path: path, contents: isFolder ? Data() : nil)
    }
}

/// What the check reads of a built app: its Info.plist, every strings file at any depth, a file beside the Info.plist
/// that can stand for it, and links that lead out.
func builtApp(at app: URL) -> BuiltApp {
    let start = app.resolvingSymlinksInPath().path + "/"
    let contents = app.appending(path: "Contents")
    var built = BuiltApp(plist: plist(at: contents.appending(path: "Info.plist")))
    let beside = (try? FileManager.default.contentsOfDirectory(atPath: contents.path)) ?? []
    built.files = beside.filter(isStandIn).map { RepositoryFile(path: "Contents/\($0)", contents: Data()) }
    for path in (FileManager.default.enumerator(atPath: app.path)?.compactMap { $0 as? String } ?? []).sorted() {
        let file = app.appending(path: path)
        if isLink(file.path), !file.resolvingSymlinksInPath().path.hasPrefix(start) {
            built.linksOut.append(path)
        }
        if stringsEndings.contains((path as NSString).pathExtension.lowercased()) {
            built.files.append(RepositoryFile(path: path, contents: try? Data(contentsOf: file)))
        }
    }
    return built
}

/// The release of the library that its package pins: the one in the address of its archive.
func pinnedRelease() -> Release {
    let manifest = read(manifestPath)
    let start = "https://github.com/sparkle-project/Sparkle/releases/download/"
    guard let range = manifest.range(of: start),
          let release = Release(text: manifest[range.upperBound...].prefix { $0 != "/" })
    else {
        print("\(manifestPath): cannot read which release of Sparkle it pins.")
        exit(1)
    }
    return release
}

func finish(_ findings: [Finding], _ success: String) -> Never {
    for finding in findings {
        print("\(finding.place): \(finding.rule.rawValue): \(finding.message)")
    }
    if findings.isEmpty {
        print(success)
    }
    exit(findings.isEmpty ? 0 : 1)
}

let arguments = Array(CommandLine.arguments.dropFirst())
// All three arguments are paths. Neither the key nor the signature belongs on a command line or in diagnostics.
// The two base64 files hold just their text. FILE is the exact signed bytes, including any final line feed.
if arguments.first == "--verify-file" {
    guard arguments.count == 4 else { exit(2) }
    guard let bytes = try? Data(contentsOf: URL(filePath: arguments[1])),
          let key = try? String(contentsOfFile: arguments[2], encoding: .ascii),
          let signature = try? String(contentsOfFile: arguments[3], encoding: .ascii),
          isSigned(bytes, signature: signature, key: key)
    else { exit(1) }
    exit(0)
}

let isOneApp = arguments.count == 2 && ["--built", "--release"].contains(arguments[0])
guard arguments.isEmpty || isOneApp else {
    print("usage: swift \(scriptPath) [--built APP | --release APP]")
    exit(2)
}

let isBuilt = arguments.first == "--built"
tryItself(withProject: !isBuilt)

/// The app to look at, if one was given.
let app = isOneApp ? builtApp(at: URL(filePath: arguments[1], directoryHint: .isDirectory)) : nil
if let app, isBuilt {
    finish(
        builtFindings(app, feed: "", key: "", release: pinnedRelease()),
        "The app has no address to ask for updates, and no key."
    )
}

do {
    let (project, readings) = try judge(root.appending(path: projectPath), repository: root)
    let settings = projectSettings(in: project)
    let repository = try Repository(
        project: project,
        plist: plist(at: root.appending(path: plistPath)),
        text: Data(read(textPath).utf8),
        signature: try? String(contentsOf: root.appending(path: signaturePath), encoding: .utf8),
        release: pinnedRelease(),
        files: repositoryFiles()
    )
    var findings = findings(in: repository) + buildFindings(readings, of: project)
    guard let app else {
        finish(
            findings,
            settings.key.isEmpty
                ? "The address and the key for updates are empty, together: no build checks for updates."
                : "The address and the key for updates are written as they must be, the key check is signed with that "
                + "key, and only a build with \(theSwitch)=YES on the command line has them."
        )
    }
    if settings.feed.isEmpty || settings.key.isEmpty {
        findings.append(Finding(
            place: projectPath, rule: .slots, message: "a release needs an address and a key, and a slot is empty"
        ))
    }
    finish(
        findings + builtFindings(app, feed: settings.feed, key: settings.key, release: repository.release),
        "The app asks the address in \(projectPath), and checks updates with the key there. The repository is as it "
            + "must be for a release."
    )
} catch {
    print("\(projectPath): \((error as? CannotRead)?.reason ?? "the check could not make its temporary folder").")
    exit(1)
}
