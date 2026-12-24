// SPDX-License-Identifier: Apache-2.0

// Checks where the app asks for updates, the key it checks them with, and the settings that hold the update library
// (docs/engineering/updates.md §3).
//
//     swift Scripts/check-update-key.swift                  what stands in the repository
//     swift Scripts/check-update-key.swift --built APP      a built app that is not a release: it must have no address
//                                                           and no key
//     swift Scripts/check-update-key.swift --release APP    a release: it must have the ones in project.yml
//
// In the repository it holds:
//
// - update-setting: the five lines of project.yml that say what a build has. The address and the key are in a slot
//   each, and reach the app only through the switch SIGHT_UPDATES, which is empty in the file. Nothing else in the file
//   may name them;
// - update-switch: no other file sets them or the switch, but the ones in `mayNameTheSwitch` below;
// - update-slots: both slots hold something, or neither does, and the signature of the key check is there only with
//   them;
// - update-address: the address is written as https://<host name>/<number>/appcast.xml and no other way: no user name,
//   port, query, capital letter or internet address in numbers, and no name that is reserved for examples;
// - update-address-twice: the host name stands in no source or text of the app. The address has one place;
// - update-key: the key is 32 bytes in base64, written the one right way, and is no weak key (one that anyone can sign
//   for) and no example key whose private half is published;
// - update-key-slip: Config/Updates/key-check.signature is a signature of Config/Updates/key-check.txt by that key.
//   A key copied with one wrong letter is mostly still a sound key, and only this finds it;
// - update-plist: App/Info.plist holds exactly the keys in `librarySettings` and `otherPlistKeys` below, each with its
//   value. A setting that the pinned release of the library does not know is refused by name: it would hold nothing,
//   and read as if it did. Once the pin moves to a release that knows it, the setting is asked for.
//
// In a built app (update-built) it looks at the finished Info.plist, whatever put a key there: the same settings of the
// library and no other, no exception to the system's rules on network addresses and on what may change the app, and
// the address and the key as above.
//
// First it runs on made-up repositories with deliberate mistakes, a key with one wrong letter in each place among them,
// and fails unless it reports each mistake by its rule and nothing in the ones without a mistake. The keys for that are
// made from fixed texts as it runs; no private key is in the repository.
//
// What it does not see: whether the address and the key are the maintainer's. A change that replaces both, with a
// signature that fits, passes, and is for the maintainer to see before merging it (docs/engineering/updates.md §3.3).
//
// Prints one line per problem and exits with status 1 if there is any.

// `swift` runs a script from a single file, so this one is longer than SwiftLint's file length limit.
// swiftlint:disable file_length

import CryptoKit
import Foundation

enum Rule: String {
    case setting = "update-setting"
    case switchElsewhere = "update-switch"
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

let feedSlot = "SIGHT_UPDATE_FEED_YES"
let keySlot = "SIGHT_UPDATE_KEY_YES"
let feedKey = "SUFeedURL"
let publicKeyKey = "SUPublicEDKey"

/// How every name of a setting of ours that has to do with updates starts, the switch included.
let settingStem = "SIGHT_UPDATE"

/// The files besides project.yml, App/Info.plist and this one that may name the switch or the slots. The script that
/// makes a release is added here when there is one: it alone passes SIGHT_UPDATES=YES.
let mayNameTheSwitch: Set<String> = []

/// The settings of project.yml that are written one way only, with the text after the colon.
let fixedSettings = [
    "SIGHT_UPDATES": #""""#,
    "SIGHT_UPDATE_FEED": "$(SIGHT_UPDATE_FEED_$(SIGHT_UPDATES))",
    "SIGHT_UPDATE_KEY": "$(SIGHT_UPDATE_KEY_$(SIGHT_UPDATES))",
]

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

/// What is wrong with a key by itself, or `nil`.
func problem(withKey text: String) -> String? {
    guard let bytes = bytes(ofBase64: text, count: 32) else {
        return "the key is not 32 bytes in base64, 43 letters and one =, as Sparkle's generate_keys prints it"
    }
    var withoutSign = bytes
    withoutSign[31] &= 0x7F
    if smallOrderY.contains(withoutSign) || isWrittenTwice(bytes) {
        return "the key is a weak one: a signature for it can be made without a private key"
    }
    let hex = bytes.map { String(format: "%02x", $0) }.joined()
    if exampleKeys.contains(hex) || text == madeUpKey().publicKey.rawRepresentation.base64EncodedString() {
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
    var project: String
    /// `nil` if the file cannot be read as a dictionary.
    var plist: [String: PlistValue]?
    var text: Data
    /// `nil` if there is no such file.
    var signature: String?
    /// The release of the library that the package's manifest pins.
    var release: Release
    /// Settings, scripts and workflows, by path: what could set the switch or a slot.
    var settingFiles: [String: String]
    /// Sources and texts of the app, by path.
    var appFiles: [String: String]
}

/// The five lines of project.yml, as read.
struct ProjectSettings {
    var feed = ""
    var key = ""
    var findings: [Finding] = []
}

/// A line of a project file without its comment: `#` at the start of the line or after white space begins one.
func withoutComment(_ line: Substring) -> Substring {
    var previous: Character = " "
    for position in line.indices {
        if line[position] == "#", previous.isWhitespace {
            return line[..<position]
        }
        previous = line[position]
    }
    return line
}

/// Reads the five lines. Each stands once, in `settings:`, `base:`, and no other line of the file names a setting that
/// starts as they do.
func projectSettings(in project: String) -> ProjectSettings {
    var result = ProjectSettings()
    var seen: Set<String> = []
    var section = ""
    var group = ""
    for (offset, raw) in project.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
        let line = withoutComment(raw)
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { continue }
        let indent = line.prefix { $0 == " " }.count
        if indent == 0 {
            (section, group) = (trimmed, "")
        } else if indent == 2 {
            group = trimmed
        }
        guard trimmed.contains(settingStem) else { continue }
        let name = String(trimmed.prefix { $0 != ":" })
        let value = trimmed.dropFirst(name.count + 1).trimmingCharacters(in: .whitespaces)
        let place = "\(projectPath):\(offset + 1)"
        let isInPlace = indent == 4 && section == "settings:" && group == "base:" && seen.insert(name).inserted
        if isInPlace, let fixed = fixedSettings[name], value == fixed {
            continue
        }
        if isInPlace, name == feedSlot || name == keySlot, let text = plainText(value) {
            if name == feedSlot {
                result.feed = text
            } else {
                result.key = text
            }
            continue
        }
        result.findings.append(Finding(
            place: place, rule: .setting,
            message: "this line names a setting of the app's updates, and is not one of the five that may, "
                + "written as they are and where they are: in settings, base, each once"
        ))
    }
    for name in (Array(fixedSettings.keys) + [feedSlot, keySlot]).sorted() where !seen.contains(name) {
        result.findings.append(Finding(
            place: projectPath, rule: .setting, message: "there is no line for \(name) in settings, base"
        ))
    }
    return result
}

/// What stands between two double quotes, if a value is written so and holds no quote or escape.
func plainText(_ value: String) -> String? {
    guard value.count >= 2, value.hasPrefix("\""), value.hasSuffix("\"") else { return nil }
    let inside = value.dropFirst().dropLast()
    return inside.contains("\"") || inside.contains("\\") ? nil : String(inside)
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
func slotFindings(_ settings: ProjectSettings, text: Data, signature: String?) -> [Finding] {
    let (feed, key) = (settings.feed, settings.key)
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
    if let problem = problem(withKey: key) {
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
        + slotFindings(settings, text: repository.text, signature: repository.signature)
        + plistFindings(repository.plist, release: repository.release)
    for (path, text) in repository.settingFiles.sorted(by: { $0.key < $1.key })
        where !mayNameTheSwitch.contains(path) && text.contains(settingStem)
    {
        findings.append(Finding(
            place: path, rule: .switchElsewhere,
            message: "it names a setting of the app's updates. Only the script that makes a release may"
        ))
    }
    if let host = host(ofAddress: settings.feed) {
        for (path, text) in repository.appFiles.sorted(by: { $0.key < $1.key })
            where text.range(of: host, options: .caseInsensitive) != nil
        {
            findings.append(Finding(
                place: path, rule: .addressTwice,
                message: "it holds the host name of the address in \(feedSlot), which has one place, \(projectPath)"
            ))
        }
    }
    return findings
}

/// Every problem with the finished Info.plist of a built app, which must have the address and the key given.
func builtFindings(_ plist: [String: PlistValue]?, feed: String, key: String, release: Release) -> [Finding] {
    guard let plist else {
        return [Finding(place: "the app", rule: .built, message: "its Info.plist cannot be read")]
    }
    var findings: [Finding] = []
    func report(_ message: String) {
        findings.append(Finding(place: "the app", rule: .built, message: message))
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
    // by https, and a list of who else may change the app.
    let systemExceptions = ["NSAppTransportSecurity", "NSUpdateSecurityPolicy"]
    for key in plist.keys.sorted()
        where expected[key] == nil && (key.hasPrefix("SU") || systemExceptions.contains(key))
    {
        report("it holds \(key), which it may not")
    }
    return findings
}

// MARK: - Made-up repositories with deliberate mistakes

/// A key for the made-up repositories, made from a fixed text: its private half is no secret, so `problem(withKey:)`
/// refuses it as an example anywhere but there, where `madeUpKey(2)` and on are used.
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

func madeUpProject(feed: String, key: String) -> String {
    """
    name: Made
    settings:
      base:
        # SIGHT_UPDATES in a comment is not a setting
        SIGHT_UPDATES: ""
        SIGHT_UPDATE_FEED: $(SIGHT_UPDATE_FEED_$(SIGHT_UPDATES))
        SIGHT_UPDATE_KEY: $(SIGHT_UPDATE_KEY_$(SIGHT_UPDATES))
        SIGHT_UPDATE_FEED_YES: "\(feed)"
        SIGHT_UPDATE_KEY_YES: "\(key)"
    targets:
      Made:
        settings:
          base:
            PRODUCT_NAME: Made
    """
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
        settingFiles: ["Scripts/made-up": "SIGHT_SIGN=YES"],
        appFiles: ["App/Made.swift": "let page = \"https://other.made-up.app\""]
    )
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

func settingMistake(_ what: String, _ old: String, _ new: String) -> Mistake {
    Mistake(what, .setting, madeUp(nil)) { $0.project = $0.project.replacingOccurrences(of: old, with: new) }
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
            $0.appFiles["App/Again.swift"] = "let host = \"Updates.made-up.app\""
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
        settingMistake("the switch turned on for every build", #"SIGHT_UPDATES: """#, #"SIGHT_UPDATES: "YES""#),
        settingMistake("the switch turned on in a target", "PRODUCT_NAME: Made", "SIGHT_UPDATES: \"YES\""),
        settingMistake("the switch among other settings", "PRODUCT_NAME: Made", "{SIGHT_UPDATES: YES}"),
        settingMistake(
            "the address past the switch",
            "$(SIGHT_UPDATE_FEED_$(SIGHT_UPDATES))",
            "$(SIGHT_UPDATE_FEED_YES)"
        ),
        settingMistake(
            "a slot written twice",
            "    SIGHT_UPDATE_KEY_YES: \"\"",
            "    SIGHT_UPDATE_KEY_YES: \"\"\n    SIGHT_UPDATE_KEY_YES: \"\""
        ),
        settingMistake("a slot left out", "    SIGHT_UPDATE_KEY_YES: \"\"\n", ""),
        settingMistake("a slot without quotes", "SIGHT_UPDATE_FEED_YES: \"\"", "SIGHT_UPDATE_FEED_YES: none"),
        settingMistake(
            "another setting of the same stem",
            "SIGHT_UPDATES: \"\"",
            "SIGHT_UPDATES: \"\"\n    SIGHT_UPDATE_OTHER: \"\""
        ),
        settingMistake("settings of one configuration", "  base:\n    #", "  configs:\n    #"),
        Mistake("the switch in a script", .switchElsewhere, madeUp(nil)) {
            $0.settingFiles["Scripts/other"] = "xcodebuild build SIGHT_UPDATES=YES"
        },
        Mistake("a slot in the signing settings", .switchElsewhere, madeUp(nil)) {
            $0.settingFiles["Config/Made.xcconfig"] = "SIGHT_UPDATE_KEY = made-up"
        },
    ]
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
    return mistakes
}

/// A made-up built app: what it holds, what it must have, and whether that is right.
struct BuiltCase {
    let what: String
    let plist: [String: PlistValue]?
    let isRelease: Bool
    let isRight: Bool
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
    return right
        + builds.map { BuiltCase(what: $0.0, plist: $0.1, isRelease: false, isRight: false) }
        + releases.map { BuiltCase(what: $0.0, plist: $0.1, isRelease: true, isRight: false) }
}

/// Runs the check on what is made up, and stops if it misses a mistake or reports one that is not there.
func tryItself() {
    var failures: [String] = []
    for (what, repository) in [
        ("empty slots", madeUp(nil)), ("filled slots", madeUp(2)),
        ("empty slots with Sparkle 2.11.0", madeUp(nil, release: Release(2, 11, 0))),
        ("filled slots with Sparkle 2.12.3", madeUp(3, release: Release(2, 12, 3))),
    ] {
        failures += findings(in: repository).map { "\(what): reported \($0.rule.rawValue), and nothing is wrong" }
    }
    let mistakes = keyMistakes() + addressMistakes() + settingMistakes() + plistMistakes()
    for mistake in mistakes {
        let rules = Set(findings(in: mistake.repository).map(\.rule))
        if !rules.contains(mistake.rule) {
            failures.append("\(mistake.what): not reported as \(mistake.rule.rawValue)")
        }
    }
    // With the key and the address each right by itself, no other rule may speak up for it.
    for mistake in mistakes where [.slip, .key, .address, .addressTwice, .plist].contains(mistake.rule) {
        for rule in Set(findings(in: mistake.repository).map(\.rule)).subtracting([mistake.rule]) {
            failures.append("\(mistake.what): also reported as \(rule.rawValue)")
        }
    }
    let cases = builtCases()
    for built in cases {
        let found = builtFindings(
            built.plist, feed: built.isRelease ? madeUpAddress : "", key: built.isRelease ? base64(madeUpKey(2)) : "",
            release: Release(2, 10, 1)
        )
        if found.isEmpty != built.isRight {
            failures.append("\(built.what): \(built.isRight ? "reported, and nothing is wrong" : "not reported")")
        }
    }
    guard failures.isEmpty else {
        print("The update key's check does not hold its own made-up cases:")
        failures.forEach { print("  \($0)") }
        exit(1)
    }
    print("Refused all \(mistakes.count) deliberate mistakes with the update key, the address and the settings, "
        + "and \(cases.count(where: { !$0.isRight })) made-up apps.")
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

/// The names of the files at the top of the repository that could hold a setting: not project.yml, which is read by
/// itself, and not a document.
func topFiles() -> [String] {
    let names = (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []
    return names.filter { name in
        var isFolder: ObjCBool = false
        return name != projectPath && !name.hasSuffix(".md")
            && FileManager.default.fileExists(atPath: root.appending(path: name).path, isDirectory: &isFolder)
            && !isFolder.boolValue
    }
}

/// The text files under some folders of the repository, by path. Build folders, this script and a maintainer's own
/// signing settings, which are never committed, are left out.
func texts(under folders: [String]) -> [String: String] {
    var found: [String: String] = [:]
    let start = root.path + "/"
    for folder in folders {
        let files = FileManager.default.enumerator(at: root.appending(path: folder), includingPropertiesForKeys: nil)
        while let url = files?.nextObject() as? URL {
            if url.lastPathComponent == ".build" || url.pathExtension == "xcodeproj" {
                files?.skipDescendants()
                continue
            }
            let path = url.path.hasPrefix(start) ? String(url.path.dropFirst(start.count)) : url.path
            guard path != scriptPath, !path.hasSuffix(".local.xcconfig") else { continue }
            if let text = try? String(contentsOf: url, encoding: .utf8) {
                found[path] = text
            }
        }
    }
    return found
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
let isOneApp = arguments.count == 2 && ["--built", "--release"].contains(arguments[0])
guard arguments.isEmpty || isOneApp else {
    print("usage: swift \(scriptPath) [--built APP | --release APP]")
    exit(2)
}

tryItself()

let settings = projectSettings(in: read(projectPath))
if isOneApp {
    let isRelease = arguments[0] == "--release"
    if isRelease, settings.feed.isEmpty || settings.key.isEmpty {
        print("\(projectPath): update-slots: a release needs an address and a key, and a slot is empty.")
        exit(1)
    }
    let app = URL(filePath: arguments[1], directoryHint: .isDirectory)
    finish(
        builtFindings(
            plist(at: app.appending(path: "Contents/Info.plist")),
            feed: isRelease ? settings.feed : "", key: isRelease ? settings.key : "", release: pinnedRelease()
        ),
        isRelease ? "The app asks the address in \(projectPath), and checks updates with the key there."
            : "The app has no address to ask for updates, and no key."
    )
}

let repository = Repository(
    project: read(projectPath),
    plist: plist(at: root.appending(path: plistPath)),
    text: Data(read(textPath).utf8),
    signature: try? String(contentsOf: root.appending(path: signaturePath), encoding: .utf8),
    release: pinnedRelease(),
    settingFiles: texts(under: ["Config", "Scripts", ".github", "Tests"])
        .merging(topFiles().map { ($0, read($0)) }) { first, _ in first },
    appFiles: texts(under: ["App", "Packages", "Resources", "Extensions", "Helper"])
)
finish(
    findings(in: repository),
    settings.key.isEmpty
        ? "The address and the key for updates are empty, together: no build checks for updates."
        : "The address and the key for updates are written as they must be, and the key check is signed with that key."
)
