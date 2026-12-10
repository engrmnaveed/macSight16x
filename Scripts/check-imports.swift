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
// Demo mode reads nothing of the Mac, its settings or its clock (architecture §15.1): SightDemo's own code, with its
// comments taken out, imports no system module but Foundation and Synchronization, and not SightSampling; names no type
// that SightVitals declares as a source or a sampler; and uses nothing `import Foundation` brings in that reads the Mac
// or its clock (`ProcessInfo`, `FileManager`, `sysctlbyname`, `Date()`, `TimeZone.current` and the like: see
// `DemoCheck.macReads`).
//
// The sampling provider's pass and seams read nothing of the Mac themselves (architecture §16.9): SightSampling's own
// code outside its live readers' folder, with its comments taken out, imports no module but Foundation and the Sight
// modules §3 allows it, and uses nothing `import Foundation` reaches that reads the Mac, its clock or chance
// (`proc_listpids`, `Date()`, `getpid`, `DispatchQueue`, `UUID()` and the like: `SamplingCheck.pureReads`). The live
// readers' folder may import Darwin, Dispatch, Security and Synchronization as well, and never reads arguments or
// environment values or calls the undocumented interfaces the decisions leave out (`SamplingCheck.liveNeverReads`).
// First the rule runs on Scripts/fixtures/sampling-imports-violations.swift and sampling-live-violations.swift, files
// of deliberate mistakes that are never built, and fails unless it refuses exactly the lines marked there
// (`SamplingCheck`). It also fails if either folder does not exist or holds no Swift file, and proves that on a folder
// that does not exist and on one that holds no Swift file (Scripts/fixtures/sampling-imports-no-swift).
//
// A test target may import its module under test, whatever that module may import, and the modules
// `ImportRules.testImports` lists for it.
// Outside SightDemo and SightSampling, system modules other than the interface frameworks are not restricted here.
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
        // What the app shows, worked out from the vitals: the menu bar meter's quantizer and presenter. Only the app
        // imports it, and it imports no interface framework: SightUI's model types, not its views.
        "SightPresentation": ["SightCore", "SightVitals", "SightExplain", "SightUI"],
        // The sampling provider (M2-00): only the app imports it. It is not a model package, so neither the store,
        // the sentences nor demo mode may import it, and the network filter never links it.
        "SightSampling": ["SightCore", "SightNet", "SightActorsCore"],
    ]

    /// Sight modules a test target may import beyond its own module's rule. SightPresentation's tests check the meter
    /// against demo mode's sample hour; the library itself never links demo mode (a lead's ruling on M1-10).
    static let testImports: [String: Set<String>] = ["SightPresentation": ["SightDemo"]]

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
        let sightAllowed = isTest ? rule.union([module]).union(ImportRules.testImports[module] ?? []) : rule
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

/// Demo mode serves fixtures and reads nothing of the Mac it runs on, of its settings or of its clock (architecture
/// §15.1). So SightDemo's own code, with its comments taken out:
/// - imports no system module but Foundation and Synchronization, and not SightSampling, the sampling provider;
/// - names neither `MetricSource` nor any type that SightVitals declares as a source, a sampler or a per-process
///   sampler: the types that read the Mac. Those types are found from their declarations, so a source added later is
///   covered without a change here;
/// - uses none of what `import Foundation` brings in that reads the Mac or its clock: see `macReads`.
enum DemoCheck {
    static let folder = "Packages/SightDemo/Sources"
    static let vitalsFolder = "Packages/SightVitals/Sources"
    static let systemImports: Set<String> = ["Foundation", "Synchronization"]
    /// Sight modules that read the Mac, which demo mode may never import whatever the import rules above allow.
    static let readerModules: Set<String> = ["SightSampling"]
    /// A type that conforms to one of these reads the Mac.
    static let readerProtocols = ["MetricSource", "VitalsProvider", "ProcessUsageProvider"]

    /// What `import Foundation` brings in that reads the Mac, its settings or its clock, as a pattern on code with the
    /// text of its string literals blanked out, and what to call it in a message.
    ///
    /// A bare `.now` or `.current` is not refused where it could name something else: `.now` is the sample day's, and
    /// `.current` is a battery metric. `.current` is refused where nothing stands before the dot, as in
    /// `calendar.timeZone = .current`.
    static let macReads: [(what: String, pattern: String)] = [
        (
            "a Foundation type that reads the Mac",
            #"\b(?:ProcessInfo|FileManager|FileHandle|Process|Host|UserDefaults)\b"#
        ),
        (
            "a Foundation function that reads the Mac",
            #"\b(?:NSUserName|NSFullUserName|NSHomeDirectory|NSTemporaryDirectory)\b"#
        ),
        (
            "a system call that reads the Mac",
            #"\b(?:sysctl\w*|host_\w+|mach_\w+|proc_\w+|getifaddrs|getloadavg|gethostname|uname|getenv)\b"#
        ),
        (
            "the system clock",
            #"\bDate\s*\.\s*now\b|\bDate\s*(?:\.\s*init\s*)?\(\s*\)|"#
                + #"\b(?:ContinuousClock|SuspendingClock|CFAbsoluteTimeGetCurrent|gettimeofday|clock_gettime\w*)\b"#
        ),
        (
            "the person's time zone, locale or calendar",
            #"\b(?:TimeZone|Locale|Calendar)\s*\.\s*(?:current|autoupdatingCurrent)\b|\.\s*autoupdatingCurrent\b|"#
                + #"(?<![\w)\]}>"?!]\s{0,80})\.\s*current\b"#
        ),
    ]

    static let declarationPattern: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"^[ \t]*(?:public[ \t]+|package[ \t]+)?(?:final[ \t]+)?(?:actor|class|struct|enum)[ \t]+"#
            + #"([A-Z][A-Za-z0-9_]*)(?:<[^>{]*>)?[ \t]*:([^{]*)\{"#,
        options: [.anchorsMatchLines]
    )

    static func run(root: URL) -> [Violation] {
        let readers = readerTypes(in: root.appending(path: vitalsFolder))
        let patterns = macReads.compactMap { read in
            (try? NSRegularExpression(pattern: read.pattern)).map { (what: read.what, pattern: $0) }
        }
        guard !readers.isEmpty, patterns.count == macReads.count else {
            return [Violation(
                location: "Scripts/check-imports.swift",
                message: "found no type in SightVitals that reads the Mac, or a pattern that does not compile; "
                    + "the demo check is out of date"
            )]
        }
        let forbidden = readers.union(["MetricSource"])
        var violations: [Violation] = []
        for file in ImportCheck.swiftFiles(in: root.appending(path: folder)) {
            guard let text = try? String(contentsOf: file, encoding: .utf8) else { continue }
            let path = ImportCheck.relativePath(of: file, root: root)
            // Names are looked for in strings too, as `NSClassFromString("MemorySource")` would name one; the other
            // patterns only in code, where a word in a sample's text is no call.
            let code = SourceCleaner.clean(text, keepingStrings: true)
            violations += importViolations(in: code, path: path)
            violations += readerViolations(in: code, path: path, forbidden: forbidden)
            violations += macReadViolations(in: SourceCleaner.clean(text, keepingStrings: false), path: path, patterns)
        }
        return violations
    }

    /// An import of a system module that demo mode may not use.
    static func importViolations(in code: String, path: String) -> [Violation] {
        guard let pattern = ImportCheck.importPattern else { return [] }
        var violations: [Violation] = []
        for match in pattern.matches(in: code, range: NSRange(code.startIndex..., in: code)) {
            guard let nameRange = Range(match.range(at: 1), in: code) else { continue }
            let module = String(code[nameRange])
            if readerModules.contains(module) {
                violations.append(Violation(
                    location: "\(path):\(line(of: nameRange.lowerBound, in: code))",
                    message: "SightDemo may not import \(module), which reads the Mac: demo mode serves fixtures"
                ))
            } else if !module.hasPrefix("Sight"), !systemImports.contains(module) {
                violations.append(Violation(
                    location: "\(path):\(line(of: nameRange.lowerBound, in: code))",
                    message: "SightDemo may not import \(module): demo mode reads nothing of the Mac"
                ))
            }
        }
        return violations
    }

    /// A mention of a type that reads the Mac.
    static func readerViolations(in code: String, path: String, forbidden: Set<String>) -> [Violation] {
        var violations: [Violation] = []
        for (number, line) in code.components(separatedBy: "\n").enumerated() {
            for name in forbidden.sorted() where mentions(name, in: line) {
                violations.append(Violation(
                    location: "\(path):\(number + 1)",
                    message: "SightDemo may not name \(name), which reads the Mac: demo mode serves fixtures"
                ))
            }
        }
        return violations
    }

    /// A use of something `Foundation` brings in that reads the Mac, its settings or its clock.
    static func macReadViolations(
        in code: String,
        path: String,
        _ patterns: [(what: String, pattern: NSRegularExpression)]
    ) -> [Violation] {
        var violations: [Violation] = []
        for read in patterns {
            for match in read.pattern.matches(in: code, range: NSRange(code.startIndex..., in: code)) {
                guard let range = Range(match.range, in: code) else { continue }
                let written = code[range].split(whereSeparator: \.isWhitespace).joined()
                violations.append(Violation(
                    location: "\(path):\(line(of: range.lowerBound, in: code))",
                    message: "SightDemo may not use \(read.what) (\(written)): "
                        + "demo mode reads nothing of the Mac, its settings or its clock"
                ))
            }
        }
        return violations
    }

    /// The line a position is on, counting from 1.
    static func line(of position: String.Index, in code: String) -> Int {
        code[..<position].count(where: { $0 == "\n" }) + 1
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

/// Takes the comments out of Swift source, and optionally the text inside string literals, leaving every other
/// character and every newline where it was: a line of the result is the same line of the source.
///
/// It knows line comments, block comments (which nest in Swift) and string literals of every kind (single-line,
/// multi-line and raw, with escapes and interpolations), so that `//` in a URL does not hide the rest of its line and
/// a comment marker inside a string does not start a comment. The code inside an interpolation is code.
struct SourceCleaner {
    /// How a string literal opens: after some `#`, one `"` or three.
    private struct Opening {
        let hashes: Int
        let quotes: Int
    }

    private let scalars: [Unicode.Scalar]
    private let keepsStrings: Bool
    private var position = 0
    private var output = String.UnicodeScalarView()

    /// `text` without its comments, and without the text of its string literals unless `keepingStrings`.
    static func clean(_ text: String, keepingStrings: Bool) -> String {
        var cleaner = SourceCleaner(scalars: Array(text.unicodeScalars), keepsStrings: keepingStrings)
        cleaner.scanCode(insideInterpolation: false)
        return String(cleaner.output)
    }

    /// Copies code to the end of the text, or, inside an interpolation, to the `)` that closes it, which is left.
    private mutating func scanCode(insideInterpolation: Bool) {
        var depth = 0
        while let scalar = peek() {
            if scalar == "/", peek(1) == "/" {
                blankLineComment()
            } else if scalar == "/", peek(1) == "*" {
                blankBlockComment()
            } else if let opening = stringOpening() {
                copyString(opening)
            } else if insideInterpolation, scalar == ")", depth == 0 {
                return
            } else {
                if insideInterpolation, scalar == "(" {
                    depth += 1
                } else if insideInterpolation, scalar == ")" {
                    depth -= 1
                }
                copy()
            }
        }
    }

    private mutating func blankLineComment() {
        while let scalar = peek(), scalar != "\n", scalar != "\r" {
            blank()
        }
    }

    private mutating func blankBlockComment() {
        var depth = 0
        while let scalar = peek() {
            if scalar == "/", peek(1) == "*" {
                depth += 1
                blank(2)
            } else if scalar == "*", peek(1) == "/" {
                depth -= 1
                blank(2)
                if depth == 0 {
                    return
                }
            } else {
                blank()
            }
        }
    }

    private func stringOpening() -> Opening? {
        var hashes = 0
        while peek(hashes) == "#" {
            hashes += 1
        }
        guard peek(hashes) == "\"" else { return nil }
        let isMultiline = peek(hashes + 1) == "\"" && peek(hashes + 2) == "\""
        return Opening(hashes: hashes, quotes: isMultiline ? 3 : 1)
    }

    /// Whether the text at an offset is `count` of `scalar`.
    private func peeks(_ scalar: Unicode.Scalar, _ count: Int, at offset: Int = 0) -> Bool {
        (0 ..< count).allSatisfy { peek(offset + $0) == scalar }
    }

    /// Copies a string literal, from its opening to its end; the text inside is blanked unless strings are kept.
    private mutating func copyString(_ opening: Opening) {
        copy(opening.hashes + opening.quotes)
        while let scalar = peek() {
            if scalar == "\\", peeks("#", opening.hashes, at: 1) {
                copy(1 + opening.hashes)
                copyEscaped()
            } else if peeks("\"", opening.quotes), peeks("#", opening.hashes, at: opening.quotes) {
                copy(opening.quotes + opening.hashes)
                return
            } else if opening.quotes == 1, scalar == "\n" {
                return
            } else {
                copyText()
            }
        }
    }

    /// What follows a backslash: an interpolation, which is code, or one character of text.
    private mutating func copyEscaped() {
        if peek() == "(" {
            copy()
            scanCode(insideInterpolation: true)
        } else {
            copyText()
        }
    }

    private func peek(_ offset: Int = 0) -> Unicode.Scalar? {
        position + offset < scalars.count ? scalars[position + offset] : nil
    }

    private mutating func copy(_ count: Int = 1) {
        for _ in 0 ..< count {
            guard let scalar = peek() else { return }
            output.append(scalar)
            position += 1
        }
    }

    /// Copies one character of a string's text, or a space for it.
    private mutating func copyText() {
        if keepsStrings {
            copy()
        } else {
            blank()
        }
    }

    /// Replaces characters by spaces, except the ends of lines.
    private mutating func blank(_ count: Int = 1) {
        for _ in 0 ..< count {
            guard let scalar = peek() else { return }
            output.append(scalar == "\n" || scalar == "\r" ? scalar : " ")
            position += 1
        }
    }
}

/// The sampling provider's pass, scheduler, gap rules and seams are pure: they read nothing of the Mac, its settings or
/// its clock, which reach them only through the seams (architecture §16.9). So SightSampling's own code, with its
/// comments taken out, imports no module but Foundation and the Sight modules architecture §3 allows it: no `Darwin`,
/// no `os`, nothing that calls the system without Foundation's name on it.
///
/// `import Foundation` also brings in the system's C library and Dispatch, so outside the live folder the code may not
/// use what reads the Mac, its clock or chance either: demo mode's list (`DemoCheck.macReads`) and the calls in
/// `pureReads`, looked for in the code with its comments and the text of its string literals taken out.
///
/// The live readers behind the seams (M2-00's third part) are the one named exception: they live in their own folder,
/// `liveFolder`, which may import the system modules in `liveImports` as well, and may make system calls, but never
/// those in `liveNeverReads`: arguments and environment values (hard rule 5) and the undocumented calls the decisions
/// leave out. The check fails if either folder does not exist or holds no Swift file. It runs first on two fixtures of
/// deliberate mistakes, one read as pure code and one as the live folder's.
enum SamplingCheck {
    static let folder = "Packages/SightSampling/Sources"
    /// The live readers' folder: the only code in SightSampling that calls the system.
    static let liveFolder = "Packages/SightSampling/Sources/SightSampling/Live"
    static let fixture = "Scripts/fixtures/sampling-imports-violations.swift"
    static let liveFixture = "Scripts/fixtures/sampling-live-violations.swift"
    /// A folder that must not exist: the rule pointed at it must fail, not pass having scanned nothing.
    static let missingFixture = "Scripts/fixtures/sampling-imports-no-such-folder"
    /// A folder that exists and holds no Swift file: the rule pointed at it must fail too.
    static let noSwiftFixture = "Scripts/fixtures/sampling-imports-no-swift"
    static let allowedImports: Set<String> = ["Foundation", "SightCore", "SightNet", "SightActorsCore"]
    /// What the live readers may import beyond `allowedImports`: the system calls (`Darwin`), the signature check
    /// (`Security`), and the signing queue's serial queue and lock (`Dispatch`, `Synchronization`).
    static let liveImports: Set<String> = allowedImports.union(["Darwin", "Dispatch", "Security", "Synchronization"])
    /// How the fixture marks a line the rule must refuse.
    static let mark = "// expect: refused"

    /// What the pass and seams may not use beyond demo mode's list, though `import Foundation` reaches it: the calls
    /// the live readers make, threads and timers, chance, and C functions declared by hand.
    static let samplerReads: [(what: String, pattern: String)] = [
        (
            "a process, kernel or name call",
            #"\b(?:getpid|getppid|geteuid|getuid|getegid|getgid|kill|waitpid|wait4|waitid|posix_spawn\w*|v?fork|"#
                + #"exec[lv]\w*|kqueue|kevent\w*|errno|dlopen|dlsym|getaddrinfo|getnameinfo)\b"#
        ),
        ("a thread, a queue or a timer", #"\b(?:Dispatch\w+|Thread|OperationQueue|RunLoop|Timer|pthread_\w+)\b"#),
        ("chance", #"\bUUID\s*\(\s*\)|\bSystemRandomNumberGenerator\b|\.\s*random\s*\("#),
        ("a C function declared by hand", #"@_silgen_name\b|@_cdecl\b"#),
    ]

    /// What the pure code may not use: demo mode's list of what reads the Mac and its clock, and `samplerReads`.
    static let pureReads = DemoCheck.macReads + samplerReads

    /// What the live readers never use: arguments and environment values (hard rule 5), the undocumented calls for a
    /// task's name port and for the responsible process (decisions #18 (d) and #15), and `sysctlbyname`, whose string
    /// would hide what it reads.
    static let liveNeverReads: [(what: String, pattern: String)] = [
        (
            "arguments or environment values (hard rule 5)",
            #"\bKERN_PROCARGS2?\b|\bgetenv\b|\benviron\b|\b_NSGetEnviron\b|\bProcessInfo\b"#
        ),
        ("an undocumented call (decisions #15 and #18)", #"\btask_(?:name_)?for_pid\b|\bresponsibility_\w+"#),
        ("sysctl by name, which hides in a string what it reads", #"\bsysctlbyname\b"#),
    ]

    static func run(root: URL) -> [Violation] {
        guard let pure = compiled(pureReads), let live = compiled(liveNeverReads) else {
            return [Violation(
                location: "Scripts/check-imports.swift",
                message: "a SightSampling pattern does not compile"
            )]
        }
        var violations = selfTest(root: root, pure: pure, live: live) + missingFolderSelfTest(root: root)
        let missing = [folder, liveFolder].compactMap { missingFolder($0, root: root) }
        guard missing.isEmpty else { return violations + missing }
        for file in ImportCheck.swiftFiles(in: root.appending(path: folder)) {
            let path = ImportCheck.relativePath(of: file, root: root)
            guard let text = try? String(contentsOf: file, encoding: .utf8) else {
                violations.append(Violation(location: path, message: "could not read the file"))
                continue
            }
            let isLive = path.hasPrefix(liveFolder + "/")
            violations += refusedImports(in: text, allowed: isLive ? liveImports : allowedImports).map { line in
                Violation(
                    location: "\(path):\(line.number)",
                    message: isLive
                        ? "SightSampling's live readers may not import \(line.module) (architecture §16.9)"
                        : "SightSampling may not import \(line.module) outside \(liveFolder): its pass and seams read "
                        + "nothing of the Mac (architecture §16.9)"
                )
            }
            violations += refusedReads(in: text, isLive ? live : pure).map { read in
                Violation(
                    location: "\(path):\(read.number)",
                    message: isLive
                        ? "SightSampling's live readers never use \(read.what) (\(read.written))"
                        : "SightSampling may not use \(read.what) (\(read.written)) outside \(liveFolder): its pass "
                        + "and seams read nothing of the Mac (architecture §16.9)"
                )
            }
        }
        return violations
    }

    /// The patterns compiled, or `nil` if one does not compile.
    static func compiled(
        _ reads: [(what: String, pattern: String)]
    ) -> [(what: String, pattern: NSRegularExpression)]? {
        let patterns = reads.compactMap { read in
            (try? NSRegularExpression(pattern: read.pattern)).map { (what: read.what, pattern: $0) }
        }
        return patterns.count == reads.count ? patterns : nil
    }

    /// One use of something the code may not use: its line, what it is, and how it was written.
    struct RefusedRead {
        let number: Int
        let what: String
        let written: String
    }

    /// Each use of something in `reads`, by line, in the code with its comments and the text of its strings taken out.
    static func refusedReads(
        in text: String,
        _ reads: [(what: String, pattern: NSRegularExpression)]
    ) -> [RefusedRead] {
        let code = SourceCleaner.clean(text, keepingStrings: false)
        var found: [RefusedRead] = []
        for read in reads {
            for match in read.pattern.matches(in: code, range: NSRange(code.startIndex..., in: code)) {
                guard let range = Range(match.range, in: code) else { continue }
                let written = code[range].split(whereSeparator: \.isWhitespace).joined()
                found.append(RefusedRead(
                    number: DemoCheck.line(of: range.lowerBound, in: code),
                    what: read.what,
                    written: written
                ))
            }
        }
        return found
    }

    /// A violation when the folder the rule names does not exist or holds no Swift file: a rule that scans nothing
    /// proves nothing.
    static func missingFolder(_ folder: String, root: URL) -> Violation? {
        var isFolder: ObjCBool = false
        let url = root.appending(path: folder)
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder), isFolder.boolValue,
              !ImportCheck.swiftFiles(in: url).isEmpty
        else {
            return Violation(
                location: folder,
                message: "the SightSampling rule names a folder that does not exist or holds no Swift file"
            )
        }
        return nil
    }

    /// Checks that the rule fails on a folder that does not exist, and on one that exists and holds no Swift file.
    static func missingFolderSelfTest(root: URL) -> [Violation] {
        guard !FileManager.default.fileExists(atPath: root.appending(path: missingFixture).path) else {
            return [Violation(
                location: missingFixture,
                message: "this path must not exist: the check uses its absence"
            )]
        }
        guard missingFolder(missingFixture, root: root) != nil else {
            return [Violation(
                location: missingFixture,
                message: "the SightSampling rule passed on a folder that does not exist"
            )]
        }
        var isFolder: ObjCBool = false
        let noSwift = root.appending(path: noSwiftFixture)
        guard FileManager.default.fileExists(atPath: noSwift.path, isDirectory: &isFolder), isFolder.boolValue,
              !((try? FileManager.default.contentsOfDirectory(atPath: noSwift.path)) ?? []).isEmpty
        else {
            return [Violation(
                location: noSwiftFixture,
                message: "this folder must exist and hold a file that is not Swift: the check uses it"
            )]
        }
        guard missingFolder(noSwiftFixture, root: root) != nil else {
            return [Violation(
                location: noSwiftFixture,
                message: "the SightSampling rule passed on a folder that holds no Swift file"
            )]
        }
        return []
    }

    /// Each import of a module not in `allowed`, by line, in the code with its comments and strings taken out.
    static func refusedImports(
        in text: String,
        allowed: Set<String> = allowedImports
    ) -> [(number: Int, module: String)] {
        guard let pattern = ImportCheck.importPattern else { return [] }
        let code = SourceCleaner.clean(text, keepingStrings: false)
        return pattern.matches(in: code, range: NSRange(code.startIndex..., in: code)).compactMap { match in
            guard let nameRange = Range(match.range(at: 1), in: code) else { return nil }
            let module = String(code[nameRange])
            guard !allowed.contains(module) else { return nil }
            return (DemoCheck.line(of: nameRange.lowerBound, in: code), module)
        }
    }

    /// Checks that the rule refuses exactly the marked lines of both fixtures: the pure one, read as pure code, among
    /// them an import of Darwin, `proc_listpids(...)` and `Date()`; the live one, read as the live folder's, among
    /// them `KERN_PROCARGS2`.
    static func selfTest(
        root: URL,
        pure: [(what: String, pattern: NSRegularExpression)],
        live: [(what: String, pattern: NSRegularExpression)]
    ) -> [Violation] {
        var violations: [Violation] = []
        for (path, isLive) in [(fixture, false), (liveFixture, true)] {
            guard ImportCheck.importPattern != nil,
                  let text = try? String(contentsOf: root.appending(path: path), encoding: .utf8)
            else {
                violations.append(Violation(location: path, message: "could not read the fixture, or the pattern"))
                continue
            }
            let marked = Set(text.components(separatedBy: "\n").enumerated().compactMap { offset, line in
                line.contains(mark) ? offset + 1 : nil
            })
            let imports = refusedImports(in: text, allowed: isLive ? liveImports : allowedImports)
            let reads = refusedReads(in: text, isLive ? live : pure)
            let refused = Set(imports.map(\.number) + reads.map(\.number))
            violations += marked.subtracting(refused).sorted().map { line in
                Violation(location: "\(path):\(line)", message: "the SightSampling rule missed this refused line")
            }
            violations += refused.subtracting(marked).sorted().map { line in
                Violation(location: "\(path):\(line)", message: "the SightSampling rule refused a line with no mark")
            }
            let needed = isLive ? ["KERN_PROCARGS2"] : ["Darwin", "proc_listpids", "Date()"]
            let shown = Set(imports.map(\.module) + reads.map(\.written))
            for example in needed where !shown.contains(example) {
                violations.append(Violation(location: path, message: "the fixture has no refused use of \(example)"))
            }
            if violations.isEmpty {
                print("Refused all \(marked.count) deliberate lines in \(path).")
            }
        }
        return violations
    }
}

let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let violations = (ImportCheck.run(root: root) + DemoCheck.run(root: root) + SamplingCheck.run(root: root)).sorted()
for violation in violations {
    print("\(violation.location): error: \(violation.message)")
}

if violations.isEmpty {
    print("Import rules hold.")
} else {
    print("\(violations.count) import rule violation(s). The rules are in docs/engineering/architecture.md "
        + "§3, §15.1, §16.9.")
    exit(1)
}
