// SPDX-License-Identifier: Apache-2.0

// Checks the package import rules in docs/engineering/architecture.md §3.
//
//     swift Scripts/check-imports.swift
//
// For every package under Packages/ it checks that:
// - every target depends only on Sight modules it may import, and on nothing outside Packages/ except the
//   third-party packages listed in `outsidePackages`, each pinned to one exact release that its committed
//   Package.resolved records from the expected address;
// - every Swift file imports only Sight modules its target may import, and third-party modules only where allowed;
// - interface frameworks (SwiftUI, AppKit and the like) are imported only where allowed:
//   SwiftUI in SightUI, nothing anywhere else.
// The network filter's folder gets its own rule once it exists, and it may import no third-party module.
// Demo mode reads nothing of the Mac (architecture §15.1): SightDemo's own code imports no system module but
// Foundation and Synchronization, and names no type that SightVitals declares as a source or a sampler.
//
// A test target may import its module under test and whatever that module may import.
// Outside SightDemo, system modules other than the interface frameworks are not restricted here.
// Prints one line per violation and exits with status 1 if there is any.

// `swift` runs a script from a single file, so this one is longer than SwiftLint's file length limit.
// swiftlint:disable file_length

import Foundation

enum ImportRules {
    /// The packages that hold models, as the "May import" column of architecture §3 uses the term.
    static let modelModules: Set<String> = [
        "SightActorsCore", "SightActorsSessions", "SightNet", "SightPolicy", "SightVitals",
    ]

    /// The Sight modules each module may import. Keep in step with architecture §3.
    static let sightImports: [String: Set<String>] = [
        "SightCore": [],
        "SightIPC": ["SightCore"],
        "SightActorsCore": ["SightCore"],
        "SightActorsSessions": ["SightCore", "SightActorsCore"],
        "SightNet": ["SightCore"],
        "SightPolicy": ["SightCore", "SightNet", "SightActorsCore"],
        "SightVitals": ["SightCore"],
        "SightStore": modelModules.union(["SightCore"]),
        // Test only: the process the store's crash test kills (Packages/SightStore/Tests/SightStoreCrashWriter).
        "SightStoreCrashWriter": ["SightCore", "SightVitals", "SightStore"],
        "SightExplain": modelModules.union(["SightCore"]),
        "SightCapture": ["SightCore", "SightNet"],
        "SightUI": ["SightCore"],
        "SightDemo": modelModules.union(["SightCore"]),
    ]

    /// Interface frameworks. A module may import one only if `uiImports` lists it for that module.
    static let uiFrameworks: Set<String> = ["AppKit", "Charts", "Cocoa", "SwiftUI", "UIKit", "WebKit"]

    /// The interface frameworks each module may import.
    static let uiImports: [String: Set<String>] = ["SightUI": ["SwiftUI"]]

    /// A third-party package a Sight package may depend on, pinned to one release.
    struct OutsidePackage {
        let identity: String
        let url: String
        let version: String
        let modules: Set<String>
    }

    /// The third-party packages each Sight package may depend on (architecture §3: GRDB.swift, app side only).
    /// Their modules may be imported only by that package's library module and its tests.
    static let outsidePackages: [String: [OutsidePackage]] = [
        "SightStore": [
            OutsidePackage(
                identity: "grdb.swift",
                url: "https://github.com/groue/GRDB.swift.git",
                version: "7.12.1",
                modules: ["GRDB"]
            ),
        ],
    ]

    /// Every third-party module some package may import.
    static var outsideModules: Set<String> {
        Set(outsidePackages.values.flatMap { $0.flatMap(\.modules) })
    }

    /// Folders outside Packages/ with their own rule, checked once they exist. None may import a third-party module:
    /// GRDB stays inside SightStore, and root code is our code only (hard rule 9).
    static let folderRules: [(path: String, allowed: ImportCheck.Allowed)] = [
        ("Extensions/NetworkFilter", .init(sight: filterImports, interface: [], outside: [])),
        ("App", .init(sight: Set(sightImports.keys), interface: uiFrameworks, outside: [])),
        ("Helper", .init(sight: Set(sightImports.keys), interface: uiFrameworks, outside: [])),
    ]
    /// The Sight modules the network filter may link (architecture §3).
    static let filterImports: Set<String> = ["SightCore", "SightIPC", "SightActorsCore", "SightNet", "SightPolicy"]
}

/// What the check needs from a package manifest.
struct PackageManifest {
    let name: String
    let localDependencyPaths: [String]
    let otherDependencyCount: Int
    /// Source-control dependencies: identity and exact version, or `nil` when the requirement is not exact.
    let sourceControl: [(identity: String, exactVersion: String?)]
    let targets: [ManifestTarget]
}

/// A target in a package manifest, with its dependencies as module names.
struct ManifestTarget {
    let name: String
    let type: String
    let path: String?
    let dependencies: [String]
}

/// One broken rule, with the file and line where it was found.
struct Violation: Comparable {
    let location: String
    let message: String

    static func < (lhs: Self, rhs: Self) -> Bool {
        (lhs.location, lhs.message) < (rhs.location, rhs.message)
    }
}

enum ImportCheck {
    /// Matches an import declaration and captures the top-level module name. Handles attributes
    /// (`@testable`, `@preconcurrency`), access levels (`public import`) and kinds (`import struct`).
    static let importPattern: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"^[ \t]*(?:@\w+(?:\([^)]*\))?[ \t]+)*(?:(?:public|package|internal|fileprivate|private)[ \t]+)?"#
            + #"import[ \t]+(?:(?:typealias|struct|class|enum|protocol|let|var|func)[ \t]+)?([A-Za-z_][A-Za-z0-9_]*)"#,
        options: [.anchorsMatchLines]
    )

    static func run(root: URL) -> [Violation] {
        var violations: [Violation] = []
        let packagesURL = root.appending(path: "Packages")
        let packageNames = (try? FileManager.default.contentsOfDirectory(atPath: packagesURL.path)) ?? []
        var seenModules: Set<String> = []

        for packageName in packageNames.sorted() {
            let packageURL = packagesURL.appending(path: packageName)
            guard FileManager.default.fileExists(atPath: packageURL.appending(path: "Package.swift").path) else {
                continue
            }
            let location = "Packages/\(packageName)/Package.swift"
            guard let manifest = dumpPackage(at: packageURL) else {
                violations.append(Violation(location: location, message: "could not read the package manifest"))
                continue
            }
            violations += checkPackage(manifest, named: packageName, at: packageURL, location: location)
            for target in manifest.targets where target.type == "regular" || target.type == "executable" {
                seenModules.insert(target.name)
            }
            for target in manifest.targets {
                violations += checkTarget(target, in: manifest, packageURL: packageURL, packageName: packageName)
            }
        }

        for module in Set(ImportRules.sightImports.keys).subtracting(seenModules).sorted() {
            violations.append(Violation(
                location: "Scripts/check-imports.swift",
                message: "there is a rule for \(module) but no such module under Packages/"
            ))
        }

        for rule in ImportRules.folderRules {
            let folder = root.appending(path: rule.path)
            guard FileManager.default.fileExists(atPath: folder.path) else { continue }
            for file in swiftFiles(in: folder) {
                violations += checkImports(in: file, root: root, owner: rule.path, allowed: rule.allowed)
            }
        }
        return violations.sorted()
    }

    // MARK: - Packages and targets

    static func checkPackage(
        _ manifest: PackageManifest,
        named packageName: String,
        at packageURL: URL,
        location: String
    ) -> [Violation] {
        var violations: [Violation] = []
        if manifest.name != packageName {
            violations.append(Violation(
                location: location,
                message: "package is named \(manifest.name) but its folder is \(packageName)"
            ))
        }
        violations += OutsideDependencyCheck.check(manifest, packageName: packageName, packageURL: packageURL)
        let packagesPath = packageURL.deletingLastPathComponent().standardizedFileURL.path
        for path in manifest.localDependencyPaths {
            let parent = URL(filePath: path).deletingLastPathComponent().standardizedFileURL.path
            if parent != packagesPath {
                violations.append(Violation(location: location, message: "depends on \(path), outside Packages/"))
            }
        }
        return violations
    }

    /// A test target may also depend on its package's executable targets, so they are built for it to run.
    static func checkTarget(
        _ target: ManifestTarget,
        in manifest: PackageManifest,
        packageURL: URL,
        packageName: String
    ) -> [Violation] {
        let isTest = target.type == "test"
        let module = isTest && target.name.hasSuffix("Tests") ? String(target.name.dropLast(5)) : target.name
        let location = "Packages/\(packageName)/Package.swift"
        guard let rule = ImportRules.sightImports[module] else {
            return [Violation(
                location: location,
                message: "\(module) has no import rule; add it to architecture §3 and to this script"
            )]
        }
        let sightAllowed = isTest ? rule.union([module]) : rule
        let executables = Set(manifest.targets.filter { $0.type == "executable" }.map(\.name))
        let dependencyAllowed = isTest ? sightAllowed.union(executables) : sightAllowed
        let uiAllowed = ImportRules.uiImports[module] ?? []
        let outsideAllowed = Set((ImportRules.outsidePackages[module] ?? []).flatMap(\.modules))

        var violations: [Violation] = []
        for dependency in target.dependencies
            where !dependencyAllowed.contains(dependency) && !outsideAllowed.contains(dependency)
        {
            violations.append(Violation(
                location: location,
                message: "target \(target.name) depends on \(dependency), which \(module) may not import"
            ))
        }

        let folder = packageURL.appending(path: target.path ?? "\(isTest ? "Tests" : "Sources")/\(target.name)")
        let root = packageURL.deletingLastPathComponent().deletingLastPathComponent()
        for file in swiftFiles(in: folder) {
            let allowed = Allowed(
                sight: sightAllowed.union([target.name]),
                interface: uiAllowed,
                outside: outsideAllowed
            )
            violations += checkImports(in: file, root: root, owner: module, allowed: allowed)
        }
        return violations
    }

    // MARK: - Source files

    /// The modules an owner may import: Sight modules, interface frameworks and third-party modules.
    struct Allowed {
        let sight: Set<String>
        let interface: Set<String>
        let outside: Set<String>
    }

    static func checkImports(in file: URL, root: URL, owner: String, allowed: Allowed) -> [Violation] {
        guard let pattern = importPattern,
              let text = try? String(contentsOf: file, encoding: .utf8)
        else {
            return [Violation(location: relativePath(of: file, root: root), message: "could not read the file")]
        }
        let knownModules = Set(ImportRules.sightImports.keys)
        var violations: [Violation] = []
        let range = NSRange(text.startIndex..., in: text)
        for match in pattern.matches(in: text, range: range) {
            guard let nameRange = Range(match.range(at: 1), in: text) else { continue }
            let imported = String(text[nameRange])
            let line = text[..<nameRange.lowerBound].count(where: { $0 == "\n" }) + 1
            let location = "\(relativePath(of: file, root: root)):\(line)"
            if ImportRules.uiFrameworks.contains(imported) && !allowed.interface.contains(imported)
                || ImportRules.outsideModules.contains(imported) && !allowed.outside.contains(imported)
            {
                violations.append(Violation(location: location, message: "\(owner) may not import \(imported)"))
            } else if imported.hasPrefix("Sight"), !allowed.sight.contains(imported) {
                let reason = knownModules.contains(imported) ? "" : " (not a module under Packages/)"
                violations.append(Violation(
                    location: location,
                    message: "\(owner) may not import \(imported)\(reason)"
                ))
            }
        }
        return violations
    }

    static func swiftFiles(in folder: URL) -> [URL] {
        guard let enumerator = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil) else {
            return []
        }
        return enumerator.compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }.sorted { $0.path < $1.path }
    }

    static func relativePath(of file: URL, root: URL) -> String {
        let rootPath = root.standardizedFileURL.path + "/"
        let path = file.standardizedFileURL.path
        return path.hasPrefix(rootPath) ? String(path.dropFirst(rootPath.count)) : path
    }

    // MARK: - Manifest reading

    /// Reads a package manifest through SwiftPM, so the check sees exactly what the build sees.
    static func dumpPackage(at packageURL: URL) -> PackageManifest? {
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/env")
        process.arguments = ["swift", "package", "dump-package", "--package-path", packageURL.path]
        let output = Pipe()
        process.standardOutput = output
        do {
            try process.run()
        } catch {
            return nil
        }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let name = json["name"] as? String,
              let dependencies = json["dependencies"] as? [[String: Any]],
              let targets = json["targets"] as? [[String: Any]]
        else {
            return nil
        }
        let localPaths = dependencies.compactMap { dependency -> String? in
            guard let fileSystem = dependency["fileSystem"] as? [[String: Any]] else { return nil }
            return fileSystem.first?["path"] as? String
        }
        let sourceControl = dependencies.compactMap { dependency -> (identity: String, exactVersion: String?)? in
            guard let entry = (dependency["sourceControl"] as? [[String: Any]])?.first,
                  let identity = entry["identity"] as? String
            else { return nil }
            let requirement = entry["requirement"] as? [String: Any]
            return (identity, (requirement?["exact"] as? [String])?.first)
        }
        return PackageManifest(
            name: name,
            localDependencyPaths: localPaths,
            otherDependencyCount: dependencies.count - localPaths.count,
            sourceControl: sourceControl,
            targets: targets.compactMap(parseTarget)
        )
    }

    /// A target dependency is `{"product": [name, package, …]}`, `{"byName": [name, …]}`
    /// or `{"target": [name, …]}`. The first element is the module name in each case.
    static func parseTarget(_ json: [String: Any]) -> ManifestTarget? {
        guard let name = json["name"] as? String, let type = json["type"] as? String else { return nil }
        let dependencies = (json["dependencies"] as? [[String: Any]] ?? []).compactMap { dependency -> String? in
            for key in ["product", "byName", "target"] {
                if let values = dependency[key] as? [Any], let first = values.first as? String {
                    return first
                }
            }
            return nil
        }
        return ManifestTarget(name: name, type: type, path: json["path"] as? String, dependencies: dependencies)
    }
}

/// Third-party packages: only those `ImportRules.outsidePackages` lists for the package, each pinned exactly, and
/// pinned in the committed Package.resolved at the expected address, so a build anywhere fetches the same code.
enum OutsideDependencyCheck {
    static func check(_ manifest: PackageManifest, packageName: String, packageURL: URL) -> [Violation] {
        let allowed = ImportRules.outsidePackages[packageName] ?? []
        var messages: [String] = []
        for dependency in manifest.sourceControl {
            guard let rule = allowed.first(where: { $0.identity == dependency.identity }) else {
                messages
                    .append("depends on \(dependency.identity), outside Packages/; add it with its ticket and a rule")
                continue
            }
            if dependency.exactVersion != rule.version {
                messages.append("pins \(dependency.identity) to something other than exactly \(rule.version)")
            }
            messages += checkResolved(rule, packageURL: packageURL)
        }
        if manifest.otherDependencyCount > manifest.sourceControl.count {
            messages.append("depends on a package outside Packages/ that is not from source control")
        }
        return messages.map { Violation(location: "Packages/\(packageName)/Package.swift", message: $0) }
    }

    static func checkResolved(_ rule: ImportRules.OutsidePackage, packageURL: URL) -> [String] {
        guard let data = try? Data(contentsOf: packageURL.appending(path: "Package.resolved")),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let pins = json["pins"] as? [[String: Any]]
        else {
            return ["has no readable Package.resolved beside it; commit it with the dependency"]
        }
        let pin = pins.first { $0["identity"] as? String == rule.identity }
        let state = pin?["state"] as? [String: Any]
        guard pin?["location"] as? String == rule.url, state?["version"] as? String == rule.version else {
            return ["Package.resolved does not pin \(rule.identity) \(rule.version) from \(rule.url)"]
        }
        return []
    }
}

/// Demo mode serves fixtures and reads nothing of the Mac it runs on (architecture §15.1). So SightDemo's own code
/// imports no system module but Foundation and Synchronization, and names neither `MetricSource` nor any type that
/// SightVitals declares as a source, a sampler or a per-process sampler: the types that read the Mac. Those types are
/// found from their declarations, so a source added later is covered without a change here.
enum DemoCheck {
    static let folder = "Packages/SightDemo/Sources"
    static let vitalsFolder = "Packages/SightVitals/Sources"
    static let systemImports: Set<String> = ["Foundation", "Synchronization"]
    /// A type that conforms to one of these reads the Mac.
    static let readerProtocols = ["MetricSource", "VitalsProvider", "ProcessUsageProvider"]

    static let declarationPattern: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"^[ \t]*(?:public[ \t]+|package[ \t]+)?(?:final[ \t]+)?(?:actor|class|struct|enum)[ \t]+"#
            + #"([A-Z][A-Za-z0-9_]*)(?:<[^>{]*>)?[ \t]*:([^{]*)\{"#,
        options: [.anchorsMatchLines]
    )

    static func run(root: URL) -> [Violation] {
        let readers = readerTypes(in: root.appending(path: vitalsFolder))
        guard !readers.isEmpty, let importPattern = ImportCheck.importPattern else {
            return [Violation(
                location: "Scripts/check-imports.swift",
                message: "found no type in SightVitals that reads the Mac; the demo check is out of date"
            )]
        }
        let forbidden = readers.union(["MetricSource"])
        var violations: [Violation] = []
        for file in ImportCheck.swiftFiles(in: root.appending(path: folder)) {
            guard let text = try? String(contentsOf: file, encoding: .utf8) else { continue }
            let path = ImportCheck.relativePath(of: file, root: root)
            for (number, line) in text.components(separatedBy: "\n").enumerated() {
                let code = line.components(separatedBy: "//").first ?? ""
                let range = NSRange(code.startIndex..., in: code)
                if let match = importPattern.firstMatch(in: code, range: range),
                   let nameRange = Range(match.range(at: 1), in: code)
                {
                    let module = String(code[nameRange])
                    if !module.hasPrefix("Sight"), !systemImports.contains(module) {
                        violations.append(Violation(
                            location: "\(path):\(number + 1)",
                            message: "SightDemo may not import \(module): demo mode reads nothing of the Mac"
                        ))
                    }
                }
                for name in forbidden.sorted() where mentions(name, in: code) {
                    violations.append(Violation(
                        location: "\(path):\(number + 1)",
                        message: "SightDemo may not name \(name), which reads the Mac: demo mode serves fixtures"
                    ))
                }
            }
        }
        return violations
    }

    /// The types declared in SightVitals that conform to a reader protocol.
    static func readerTypes(in folder: URL) -> Set<String> {
        guard let pattern = declarationPattern else { return [] }
        var readers: Set<String> = []
        for file in ImportCheck.swiftFiles(in: folder) {
            guard let text = try? String(contentsOf: file, encoding: .utf8) else { continue }
            for match in pattern.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                guard let nameRange = Range(match.range(at: 1), in: text),
                      let conformanceRange = Range(match.range(at: 2), in: text)
                else { continue }
                let conformances = text[conformanceRange].split(separator: ",").map {
                    $0.trimmingCharacters(in: .whitespacesAndNewlines)
                }
                if conformances.contains(where: readerProtocols.contains) {
                    readers.insert(String(text[nameRange]))
                }
            }
        }
        return readers
    }

    /// Whether code names an identifier as a whole word.
    static func mentions(_ name: String, in code: String) -> Bool {
        var searchRange = code.startIndex ..< code.endIndex
        while let found = code.range(of: name, range: searchRange) {
            let before = found.lowerBound == code.startIndex ? nil : code[code.index(before: found.lowerBound)]
            let after = found.upperBound == code.endIndex ? nil : code[found.upperBound]
            if !isIdentifierCharacter(before), !isIdentifierCharacter(after) {
                return true
            }
            searchRange = found.upperBound ..< code.endIndex
        }
        return false
    }

    static func isIdentifierCharacter(_ character: Character?) -> Bool {
        guard let character else { return false }
        return character.isLetter || character.isNumber || character == "_"
    }
}

let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let violations = (ImportCheck.run(root: root) + DemoCheck.run(root: root)).sorted()
for violation in violations {
    print("\(violation.location): error: \(violation.message)")
}

if violations.isEmpty {
    print("Import rules hold.")
} else {
    print("\(violations.count) import rule violation(s). The rules are in docs/engineering/architecture.md §3, §15.1.")
    exit(1)
}
