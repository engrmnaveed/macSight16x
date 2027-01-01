// SPDX-License-Identifier: Apache-2.0

// Checks the package import rules in docs/engineering/architecture.md §3.
//
//     swift Scripts/check-imports.swift
//
// For every package under Packages/ it checks that:
// - every target depends only on Sight modules it may import, and on nothing outside Packages/ except the
//   third-party packages listed in `outsidePackages`, each pinned to the commit of one release in its manifest, and in
//   its committed Package.resolved from the expected address. That is proved on made-up manifests and records
//   (`OutsideDependencyCheck`, in this script);
// - no package holds built code (a binary target) except the archives listed in `binaryArchives`, each at its own
//   address and pinned by its SHA-256, which SwiftPM compares with the bytes it fetched. That is proved on manifests of
//   deliberate mistakes (`BinaryArchiveCheck`, in this script; in the two tools' packages and every spike's too);
// - every Swift file imports only Sight modules its target may import, and third-party modules only where allowed. That
//   is proved on a fixture read as a source of each module and of the app, the filter and the helper, of which the last
//   two may not import a Sight module that links third-party code either (`OutsideImportCheck`,
//   Scripts/fixtures/outside-imports-violations.swift);
// - every Swift file of every target (sources, tests and executables) imports only its target's own module, modules
//   its target declares as dependencies in the manifest, directly, and the system modules `DependencyCheck` lists:
//   Scripts/check-packages builds packages into shared build folders, where an undeclared module another package
//   built would still be found (`DependencyCheck`; in the two tools' packages and every spike's too);
// - interface frameworks (SwiftUI, AppKit and the like) are imported only where allowed:
//   SwiftUI and CoreText in SightUI, nothing in any other module, and in the app everything but CoreText. That is
//   proved on a fixture of deliberate mistakes, read as a source of each (`InterfaceImportCheck`,
//   Scripts/fixtures/interface-imports-violations.swift). Two test files of SightUI's, each named by its whole path,
//   may import AppKit too (`ImportRules.uiFileImports`). The rule for them is proved on a fixture of its own, read as
//   each of them and as files it must not reach (`FileImportCheck`,
//   Scripts/fixtures/window-test-imports-violations.swift).
//   `import SwiftUI` gives AppKit's types too, which this check cannot see: in SightUI's tests `ImageSourceTests`
//   refuses their names in a file that does not say `import AppKit`.
// Only App/Live may import SightFlows in the app (architecture §17, docs/decisions.md #164 c). The rule is
// proved on a fixture of its own (`AppImportCheck`, Scripts/fixtures/app-imports-violations.swift). It keeps a pipeline
// from being started by an oversight. Values of SightFlows still reach the app through SightStore, and there the
// compiler goes on: project.yml has the app built so that a file may use a member only of a module it imports itself,
// so without the import nothing can make a batch of connections for the store, nor read one it gives. The tests of the
// app's own code (Tests/App) are under the same rule and are built the same way, and may import neither the live
// readers of the sampling provider, SightSamplingLive, nor the update library's package, SightUpdates.
// Outside Packages/ it checks that:
// - App/ imports no third-party module, and every file of code that runs as root (Extensions/ and Helper/, once they
//   hold any) imports only Sight modules that link no third-party code, and system modules. That is proved on a fixture
//   (`RootCodeCheck`, Scripts/fixtures/root-imports-violations.swift);
// - a folder of root code holds nothing but Swift files, a few kinds of file that no compiler takes, and plain folders,
//   and neither such a folder nor App/ nor a package holds a link. That is proved on made-up trees (`RootCodeCheck`,
//   `LinkCheck`);
// - project.yml names no package but the folders under Packages/ and no framework that the macOS SDK does not hold,
//   compiles only folders with a rule here, and has XcodeGen write or run nothing. That is proved on made-up projects
//   (`ProjectCheck`, in this script; it asks `xcodegen`);
// - no target but the app links a product of a package that holds third-party code, whatever package the dependency
//   names, except that the app's tests link SightStore, as the files of App/ need. That is read in the project
//   `xcodegen` generates, and proved on one of deliberate mistakes (`LinkedProductCheck`).
// Demo mode reads nothing of the Mac, its settings or its clock (architecture §15.1): SightDemo's own code, with its
// comments taken out, imports no system module but Foundation and Synchronization, and not SightSampling; names no type
// that SightVitals declares as a source or a sampler; and uses nothing `import Foundation` brings in that reads the Mac
// or its clock (`ProcessInfo`, `FileManager`, `sysctlbyname`, `Date()`, `TimeZone.current` and the like: see
// `DemoCheck.macReads`).
//
// The sampling provider has two targets, and the compiler holds the boundary between them (architecture §16.9): the
// live readers, `SightSamplingLive`, depend on the pure pass and seams, `SightSampling`, never the other way round.
// The rule is restated per target (`SamplingCheck`), on code with its comments and the text of its strings taken out:
// - SightSampling imports no module but Foundation and the Sight modules §3 allows it, and uses nothing
//   `import Foundation` reaches that reads the Mac, its clock or chance (`proc_listpids`, `Date()`, `NSDate`,
//   `Date(timeIntervalSinceNow:)`, `time(` and `Foundation.time`, `clock()`, `getpid`, `getrusage`, `DispatchQueue`,
//   `UUID()`, `NSUUID()`, `random()`, `rand()`, `drand48()`, `arc4random`, `fopen`, `open(` with the arguments the
//   system's call takes, `Data(contentsOf:)` and any other type's `contentsOf:` and the like:
//   `SamplingCheck.pureReads`);
// - SightSamplingLive may import Darwin, Dispatch, Security, Synchronization and SightSampling as well, and never
//   reads arguments or environment values, calls the undocumented interfaces the decisions leave out, declares a C
//   function by hand or looks one up by its name (`@_silgen_name`, `dlsym`), calls `sysctl` by name, starts a program
//   (`posix_spawn`, `popen`, `Process`, `system`) or opens a file (`fopen`, `open`, `opendir`, `fts_open`, `readlink`,
//   `creat`, `shm_open`, `FileHandle`, `Bundle`, any type's `contentsOf:`), each a way round the seams to what hard
//   rule 5 forbids, makes a connection (`URLSession`, `connect(`), or gives the validity check a call of its own, which
//   only a test may do (`checkValidity:` or `checkFileValidity:` with anything but the call handed down, or the check
//   taken as a value) (`SamplingCheck.liveNeverReads`);
//   it calls `sysctl` only in its one wrapper, `KernelValue.swift`, which takes an enumeration of the allowed names,
//   writes no number but zero, and names no other `CTL_` or `KERN_` constant.
// First the rule runs on three fixtures of deliberate mistakes that are never built, read as the pure target, as the
// live target and as the wrapper (Scripts/fixtures/sampling-*-violations.swift), and fails unless it refuses exactly
// the lines marked there. It also fails if a target's folder does not exist or holds no Swift file, if the wrapper does
// not exist, or if the sources hold a folder that is neither target, and proves each on a path that must fail.
//
// What spelling cannot catch, and the compiler and review must, so a pass is no proof: a name built at run time (a
// string handed to something that is not refused here, such as the Objective-C runtime); arithmetic on the allowed
// constants inside the wrapper (`KERN_MAXPROC * 8 + CTL_KERN` is 49) or a number reached through a conversion; a C
// function reached through a module or type not named here; anything the system does on its own behalf inside a
// documented call; and a refused function taken as a value or called through parentheses wherever its spelling does
// not show its name. The rules refuse such a use only where they can read the name: `Darwin.open`, `Foundation.time`,
// `(open)(…)`, `(time)(…)`, a bare `open` or `system` in the live target, `AppleAnchorCheck.validity` with no call.
// They cannot refuse it under a name the code also gives its own values: `let t = clock` in the pure target, whose
// provider holds a clock of its own, `let v = validity` inside the validity check's own type, or any function once it
// has been handed on under another name and is called by that name.
//
// Two model packages are pure (architecture §3; `PureModelCheck`): the flow pipeline's model, SightFlows, and
// SightPolicy, whose evaluator the filter runs. Their sources import no module but Foundation, SightCore, SightNet,
// SightActorsCore and, for SightFlows, SightActorsSessions, and use none of what the sampling provider's pure target
// may not use (`SamplingCheck.pureReads`) nor what `PureModelCheck.furtherReads` adds: `.now`, `.continuous`,
// `.suspending`, `Task.sleep`, `randomElement`, `shuffle`, `shuffled`, `Bundle`, `FileWrapper`, `CommandLine`,
// `currentDirectory`, `homeDirectory`, `temporaryDirectory`, `checkResourceIsReachable` and `.formatted(`. The rule is
// proved for each on its own fixture (Scripts/fixtures/flows-imports-violations.swift and
// policy-imports-violations.swift), line for line, and fails if the target's folder is missing or empty, or if the
// sources hold a folder that is not the target. What spelling cannot catch is as above.
//
// The I/O registry holds things that identify a Mac beside the few figures the vitals sources may read. So the sources
// of SightVitals reach it in two files only (docs/engineering/vitals/README.md rule 9; `RegistryCheck`), on code with
// its comments and the text of its strings taken out:
// - `DeviceRegistry.swift` finds an entry, reads one key of it at a time and releases it: four calls, and no other;
// - `Disk/DriveReader.swift`, which reads documented keys, walks the drivers of drives and reads one key at a time;
// - every other file uses no IOKit function but the documented power sources interface (`IOPS…`);
// - none declares a C function by hand or looks one up by its name (`@_silgen_name`, `dlsym`).
// So no file copies an entry whole (`IORegistryEntryCreateCFProperties`), searches beyond it or writes to it
// (`IORegistryEntrySetCFProperty`). The rule lists what each file may call, so an IOKit function nobody thought of is
// refused too. It is proved on three fixtures, read as the first file, as the second and as any other
// (Scripts/fixtures/vitals-registry-*-violations.swift), line for line, and fails if the folder or a file it names does
// not exist. Which class and which keys are asked for, and that no source calls `DeviceRegistry` itself, is for the
// package's tests (`DeviceRegistryTests`): the text of a string is not read here. The rule covers the sources of the
// SightVitals target and nothing else: not another target or package, nor what a system tool would read for a source
// that ran one. What spelling cannot catch is as above.
// One file connects to a driver (`IOServiceOpen`): `Fans/SMCConnection.swift`, to that of the System Management
// Controller, to read how fast the fans turn (decision #42 C). It may open it, call its one method and close it, and
// reads no key of the registry. Its fixture is Scripts/fixtures/vitals-smc-violations.swift. The same method can write
// to the controller, which no code here may ever do. This rule does not see what a call sends. The file itself does: it
// compares each block with the project's questions before the call. The package's tests hold it to that
// (`SMCConnectionTests`, `FanSourceTests`, `PinnedCodeTests`).
// The same rule holds the HID event system, an undocumented interface that also carries keys and pointers, to one file
// and one use (decision #42 B). `Temperature/HIDEventSystem.swift` looks four of its functions up by their names, and
// there, where some names are strings, the strings are read too: only the eight functions that read a temperature may
// be named, and the types of what they work on. In every other file any name that starts with `IOHID` is refused, in a
// string or out of one. Its fixture is Scripts/fixtures/vitals-hid-violations.swift.
// It holds libIOReport, an undocumented library that reports on much more than power, in the same way (decision #42 D).
// `ComponentPower/ReportLibrary.swift` is the only other file that may look a function up by its name. Its strings are
// read too, only the seven functions that read counters may be named there, and a name that starts with `IOReport` is
// refused in every other file. Its fixture is Scripts/fixtures/vitals-energy-violations.swift. Which group of counters
// is asked for, and which of them, is for the package's tests (`ComponentPowerSourceTests`, `ReportLibraryTests`). So
// is a name that is put together from parts in that one file: `ReportLibraryTests` lists every text in it.
// How often a file uses what it may is not seen here: the package's `PinnedCodeTests` compare those two files,
// `DeviceRegistry.swift` and those that talk to the System Management Controller whole with a copy.
//
// What the person said a program is, is kept by the program's checked signature (docs/engineering/actors-and-agents.md
// §5, docs/engineering/store.md §16; `AnswerCheck`). `ProgramSignature` can also be made from two stored texts, which
// checks how they are written and not that a program ever ran with them. So outside tests:
// - `storedTeam`, the label of that initializer, is named in two files only: the type's own, and the store of the
//   answers, which reads them back. Nor is `ProgramSignature.init` taken as a value, which would show no label;
// - in SightStore, the answers' table is named in one file only, the one that holds the answers' statements. So no
//   statement of the vitals' or the connections' history, their retention and their erases among them, reaches it.
// The rule is proved on its own fixture (Scripts/fixtures/answers-violations.swift), line for line, and fails if one of
// the files it names does not exist or does not hold what it may. What spelling cannot catch: the initializer taken as
// a value where only its type says which it is (`.init`), and a table's name put together at run time, which
// Scripts/check-sql.swift refuses.
//
// What belongs to the person's own Mac is reached from the app alone (docs/engineering/views.md §17.1, §17.2;
// `LoginItemsCheck`), on code with its comments and the text of its strings taken out, tests too:
// - `App/LoginItem.swift` is the one file in App/, Extensions/, Helper/, Packages/ and Tests/ that names
//   `ServiceManagement`, `SMAppService` or `SMLoginItemSetEnabled`. So no test can change what opens at login;
// - no file under Packages/ or Tests/ takes `UserDefaults.standard`, but one test that writes to no file. A bare
//   `.standard` is the same where it follows the type's name, or goes to what is called defaults or storage;
// - no other defaults are made, handed over or held there (`UserDefaults` in any use, `CFPreferences…`), but in the
//   file that has them keep Sight's settings and in its tests;
// - no file at all names `AppStorage` or `SceneStorage`, with which SwiftUI saves by itself, in demo mode too;
// - the tests of the app's own code compile its files, so they could go through them. No file under Tests/ names what
//   in App/ reaches the login items or any defaults by itself (`LoginItem`, `WindowsShare`, `MainWindowController`) or
//   makes one of those, or makes one as `.init(isDemo:)`, but with `(isDemo: true)`, which reaches neither. A new file
//   of App/ that does so has to go on that list, and each name on it has to be declared in the file it stands for
//   (`ListedNamesCheck`).
// The rule is proved on its own fixture (Scripts/fixtures/login-items-violations.swift), read as a source of a package,
// as a test of one, as a second file of the app's, as a test of the app's own code, as the filter and the helper, and
// as the files that may. It fails if one of those does not exist or `App/LoginItem.swift` does not hold what it may.
// What spelling cannot catch: a bare `.standard` given to what another file calls by another name, since `.standard` is
// a word of other types too; a file of App/ that gives one of those on the list another name, or makes one by its type
// alone (`.init()`, `Self(isDemo:)`); a second type in a file on the list, which has room for one; a class named in a
// string; another program that is started; and the place of a window, which AppKit keeps in the defaults by itself.
//
// Sight asks the network for nothing but its updates (docs/engineering/security-privacy.md §5, "Requests over the
// network"; `NetworkRequestCheck`). So App/, Extensions/, Helper/ and Packages/, but not a package's tests, hold none
// of these, on code with its comments and the text of its strings taken out:
// - a module that asks, or that loads by itself what an address names, such as `CFNetwork`, `WebKit` and the update
//   library (`modules`);
// - what asks, by its name, such as `URLSession`, `NWConnection` and `AsyncImage` (`requests`);
// - a socket made by hand, or a host looked up, such as `connect(` and `getaddrinfo` (`socketCalls`, `lookups`,
//   `hosts`);
// - a read that takes any address, such as every type's `contentsOf:`, `URL.lines` and `InputStream(url:)` (`reads`);
// - another program, started or handed an address, such as `Process()`, `popen`, `system(`, `Link(` and `NSWorkspace`'s
//   `open` (`programs`, `programCalls`, `links`, `started`);
// - what finds a function or a class by its name, such as `dlsym` and `NSClassFromString` (`namesInStrings`);
// - `@_exported`, which hands a module on to files that do not name it.
// Each list is closed and written out in the rule, and the check fails unless the fixture shows everything on it. What
// only shares a word passes: a method, a declaration, a case or a type of ours with the name of one of the system's.
// What may stand is in `NetworkRequestCheck.exceptions`: each thing in one file, word for word as it stands there, with
// its reason. A second one in that file, or the same in another, is refused. An address that the person's browser opens
// is a constant of `SightProduct`, written out there. The rule is proved on its own fixture
// (Scripts/fixtures/network-request-violations.swift), read as each of those files and as others. It fails if one of
// them does not exist, unless its ticket is still awaited, or no longer holds what is excused. A source in another
// language is refused in these folders, and so is a target that is no test and is built from a package's folder Tests,
// but for the one program that SightStore's crash test starts (`TestsFolderCheck`). What the rule cannot see: a
// way that is on none of the lists; what the system asks for by itself inside a call; what the update library asks for,
// which its package's tests hold; a listed name written another way, such as `.init(url:)` where only the type says
// what is made; code after a pattern literal that holds a quote, which `SourceCleaner` takes for a string; a method
// reached by a selector, or a function taken as a value under its bare name (`let make = socket`); `lines` of an
// address that is not called a URL, outside `for try await`; and a link inside a text.
//
// A test target may import its module under test, whatever that module may import, and the modules
// `ImportRules.testImports` lists for it. For SightStore, that its sources may not, and that the two modules its tests
// import never import SightStore, is proved on a fixture (`TestImportCheck`,
// Scripts/fixtures/test-imports-violations.swift). So it is for SightSampling, whose tests alone import
// SightActorsSessions (Scripts/fixtures/sampling-test-imports-violations.swift).
// Outside SightDemo and SightSampling, system modules other than the interface frameworks are not restricted here.
// Prints one line per violation and exits with status 1 if there is any.

// `swift` runs a script from a single file, so this one is longer than SwiftLint's file length limit.
// swiftlint:disable file_length

import Foundation

enum ImportRules {
    /// The packages that hold models, as the "May import" column of architecture §3 uses the term.
    static let modelModules: Set<String> = [
        "SightActorsCore", "SightActorsSessions", "SightFlows", "SightNet", "SightPolicy", "SightVitals",
    ]

    /// The Sight modules each module may import. Keep in step with architecture §3.
    static let sightImports: [String: Set<String>] = [
        "SightCore": [],
        "SightIPC": ["SightCore"],
        "SightActorsCore": ["SightCore"],
        "SightActorsSessions": ["SightCore", "SightActorsCore"],
        "SightNet": ["SightCore"],
        "SightPolicy": ["SightCore", "SightNet", "SightActorsCore"],
        // The flow pipeline's model (M2-07): pure, and held to that by `PureModelCheck` below. The store implements its
        // sink and the sentences read its records, so it is a model module.
        "SightFlows": ["SightCore", "SightNet", "SightActorsCore", "SightActorsSessions"],
        "SightVitals": ["SightCore"],
        "SightStore": modelModules.union(["SightCore"]),
        // Test only: the process the store's crash test kills (Packages/SightStore/Tests/SightStoreCrashWriter).
        "SightStoreCrashWriter": ["SightCore", "SightNet", "SightVitals", "SightStore"],
        "SightExplain": modelModules.union(["SightCore"]),
        "SightCapture": ["SightCore", "SightNet"],
        "SightUI": ["SightCore"],
        // Demo mode states who made each sample connection and what the policy did with it as data, so it makes the
        // timeline's inputs itself (`DemoActivity`), and its tests check what the timeline reads (a lead's ruling on
        // M2-11, D1). The import adds no Sight module SightDemo did not already link: of the Sight modules,
        // SightExplain's own rule above allows only SightCore and the model modules, which SightDemo may import
        // already. DemoCheck still scans the demo's own sources; it does not scan SightExplain's.
        "SightDemo": modelModules.union(["SightCore", "SightExplain"]),
        // What the app shows, worked out from the vitals: the menu bar meter's quantizer and presenter. Only the app
        // and SightUpdates import it, and it imports no interface framework: SightUI's model types, not its views.
        // SightPolicy, for the holds the prompt shows and what an answer to one changes (a lead's ruling on M3-10).
        "SightPresentation": ["SightCore", "SightVitals", "SightExplain", "SightUI", "SightPolicy"],
        // The sampling provider (M2-00): only the app imports it. It is not a model package, so neither the store,
        // the sentences nor demo mode may import it, and the network filter never links it. Its pure target may not
        // import its live target; the live readers may import the pure target (architecture §16.9).
        "SightSampling": ["SightCore", "SightNet", "SightActorsCore"],
        "SightSamplingLive": ["SightCore", "SightNet", "SightActorsCore", "SightSampling"],
        // How the app updates itself (M6-02): the one module that links Sparkle. Only the app imports it. It carries
        // out what the model of updates decides (SightPresentation), in that model's words (SightExplain).
        "SightUpdates": ["SightCore", "SightExplain", "SightPresentation"],
    ]

    /// Sight modules a test target may import beyond its own module's rule. SightPresentation's tests check the meter
    /// against demo mode's sample hour; the library itself never links demo mode (a lead's ruling on M1-10). They make
    /// the activity feed's sentence context from the public suffix list and the agent registry, which the library is
    /// passed by the app and never imports (the lead's ruling on M2-11's review).
    ///
    /// SightStore's tests write demo mode's sample day into a real file and hold what a page is then told of it to what
    /// demo mode says (a lead's ruling on M2-07's P7, R11). The store's sources import neither module, and SightExplain
    /// and SightDemo never import SightStore, neither their sources nor their tests: then a sentence would depend on
    /// how a day is stored. `TestImportCheck` holds all of it.
    ///
    /// SightSampling's tests run the session engine on what the sampler tells, and hold that the order it reads
    /// signatures in never splits one session in two (a lead's ruling on M2-29's N4). Its sources never import the
    /// engine, nor does anything of SightSamplingLive, and the engine never imports the sampler. `TestImportCheck`
    /// holds that too.
    static let testImports: [String: Set<String>] = [
        "SightPresentation": ["SightDemo", "SightNet", "SightActorsCore"],
        "SightSampling": ["SightActorsSessions"],
        "SightStore": ["SightExplain", "SightDemo"],
    ]

    /// The Sight modules that a module's sources may import, or its tests, which may also import the module itself and
    /// what `testImports` adds.
    static func allowed(_ module: String, by rule: Set<String>, inTests isTest: Bool) -> Set<String> {
        isTest ? rule.union([module]).union(testImports[module] ?? []) : rule
    }

    /// Interface frameworks. A module may import one only if `uiImports` lists it for that module.
    static let uiFrameworks: Set<String> = ["AppKit", "Charts", "Cocoa", "CoreText", "SwiftUI", "UIKit", "WebKit"]

    /// The interface frameworks each module may import. CoreText measures a name in the font it is drawn in, so that
    /// the hold prompt gives it no more than its room (views.md §12.13); nothing but a view has a font to ask.
    static let uiImports: [String: Set<String>] = ["SightUI": ["CoreText", "SwiftUI"]]

    /// The interface frameworks the app and the helper may import: every one but CoreText, which is SightUI's alone.
    static let appFrameworks = uiFrameworks.subtracting(["CoreText"])

    /// The files that may import an interface framework their module may not, each by its path from the repository's
    /// root and by a lead's ruling: what reads the accessibility tree of a view in a window and sends it a key (M3-10),
    /// and the test that Glance is drawn in a window, which only AppKit can host, and not in an image alone (M1-12). No
    /// other file of SightUI may, sources or tests; a later need asks for a ruling of its own.
    static let uiFileImports: [String: Set<String>] = [
        "Packages/SightUI/Tests/SightUITests/AccessibilityTree.swift": ["AppKit"],
        "Packages/SightUI/Tests/SightUITests/GlanceWindowTests.swift": ["AppKit"],
    ]

    /// A third-party package a Sight package may depend on, pinned to the commit of one release.
    struct OutsidePackage {
        let identity: String
        let url: String
        /// The release, for a person to read. What is built is the commit.
        let version: String
        let revision: String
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
                revision: "ba709ef3c4976c5bde0eea7e997d6a7e31ac1c8d",
                modules: ["GRDB"]
            ),
        ],
    ]

    /// An archive of built code a Sight package may hold as a binary target. Its module has the target's name.
    struct BinaryArchive {
        let target: String
        let url: String
        let checksum: String
    }

    /// The archives of built code each Sight package may hold (architecture §3: Sparkle, app side only), each at one
    /// address and with one SHA-256. Their modules may be imported only by that package's library module and its tests.
    /// The digest is that of the file its publisher released, computed from the file (docs/engineering/updates.md §2).
    static let binaryArchives: [String: [BinaryArchive]] = [
        "SightUpdates": [
            BinaryArchive(
                target: "Sparkle",
                url: "https://github.com/sparkle-project/Sparkle/releases/download/2.10.1/"
                    + "Sparkle-for-Swift-Package-Manager.zip",
                checksum: "4c2e48a3e50ebcc2c88a58a4c7264a1a99c3c31857ce754357afb9cdb323022a"
            ),
        ],
    ]

    /// The third-party modules a Sight module may import: those of the packages and archives listed for it.
    static func outsideModules(of module: String) -> Set<String> {
        Set((outsidePackages[module] ?? []).flatMap(\.modules)).union((binaryArchives[module] ?? []).map(\.target))
    }

    /// The Sight modules that link third-party code.
    static var modulesWithOutsideCode: Set<String> {
        Set(outsidePackages.keys).union(binaryArchives.keys)
    }

    /// Every third-party module some package may import.
    static var outsideModules: Set<String> {
        modulesWithOutsideCode.reduce(into: []) { $0.formUnion(outsideModules(of: $1)) }
    }

    /// What the code in a folder outside Packages/ may import. No such folder may import a third-party module: GRDB
    /// stays inside SightStore and Sparkle inside SightUpdates.
    struct FolderRule {
        let path: String
        let sight: Set<String>
        let interface: Set<String>
        /// Whether its code runs as root, which is our code only (hard rule 9): `RootCodeCheck` reads it more closely.
        let runsAsRoot: Bool
        /// Of the Sight modules that are not allowed, those that will be, each with what has to come first.
        var notYet: [String: String] = [:]

        var allowed: ImportCheck.Allowed {
            .init(sight: sight, interface: interface, outside: [], notYet: notYet)
        }
    }

    /// The folders with a rule, checked once they exist. A file is under the rule with the longest path that holds it:
    /// the rule for Extensions is for every extension that has none of its own, Endpoint Security's among them.
    static let folderRules = [
        FolderRule(
            path: "App",
            sight: Set(sightImports.keys).subtracting(notYetInTheApp.keys),
            interface: appFrameworks,
            runsAsRoot: false,
            notYet: notYetInTheApp
        ),
        // The tests of the app's own code (project.yml, SightAppTests) read what the app reads, but for two modules.
        // The live readers of processes and connections look at every process, and a test looks only at one it started
        // itself (docs/decisions.md #64). The update library asks the network, which no test does.
        FolderRule(
            path: "Tests/App",
            sight: Set(sightImports.keys).subtracting(notYetInTheApp.keys)
                .subtracting(["SightSamplingLive", "SightUpdates"]),
            interface: appFrameworks,
            runsAsRoot: false,
            notYet: notYetInTheApp
        ),
        FolderRule(path: "Extensions", sight: ownCode, interface: [], runsAsRoot: true),
        FolderRule(path: "Extensions/NetworkFilter", sight: filterImports, interface: [], runsAsRoot: true),
        FolderRule(path: "Helper", sight: ownCode, interface: appFrameworks, runsAsRoot: true),
    ]

    /// Outside App/Live the app and its tests cannot name the pipeline. LiveWiringSourceTests guards its callers.
    static let notYetInTheApp: [String: String] = [
        "SightFlows": "nothing live may store where a connection went before docs/decisions.md #164 (c) is met",
    ]

    /// The Sight modules the network filter may link (architecture §3).
    static let filterImports: Set<String> = ["SightCore", "SightIPC", "SightActorsCore", "SightNet", "SightPolicy"]
    /// The Sight modules that link no third-party code.
    static let ownCode = Set(sightImports.keys).subtracting(modulesWithOutsideCode)

    /// The rule a file or folder is under, by its path from the repository's root.
    static func folderRule(for path: String) -> FolderRule? {
        folderRules.filter { path == $0.path || path.hasPrefix($0.path + "/") }.max { $0.path.count < $1.path.count }
    }
}

/// What the check needs from a package manifest.
struct PackageManifest {
    let name: String
    let localDependencyPaths: [String]
    let otherDependencyCount: Int
    /// Source-control dependencies: identity and commit, or `nil` when the requirement is not a commit.
    let sourceControl: [(identity: String, revision: String?)]
    /// Each product the package declares, with the targets it is made of.
    let products: [String: [String]]
    let targets: [ManifestTarget]
}

/// A target in a package manifest, with its dependencies as module names, and as the manifest declares them.
struct ManifestTarget {
    let name: String
    let type: String
    let path: String?
    let dependencies: [String]
    let declared: [DeclaredDependency]
    /// The files and folders the target compiles, relative to its folder, when the manifest names them.
    var sources: [String]?
    /// The files and folders in the target's folder that it does not compile.
    var exclude: [String] = []
    /// Where a binary target's archive comes from, and its SHA-256. Both are missing for a file on the disk.
    var url: String?
    var checksum: String?

    /// Whether the target is built code and not sources.
    var isBinary: Bool {
        type == "binary"
    }
}

/// A dependency as a target declares it: `.product(name:package:)`, a bare name, or `.target(name:)`.
struct DeclaredDependency {
    enum Kind {
        case product
        case byName
        case target
    }

    let kind: Kind
    let name: String
    /// The package a product comes from, as the manifest names it.
    let package: String?
}

/// One broken rule, with the file and line where it was found.
struct Violation: Comparable {
    let location: String
    let message: String

    static func < (lhs: Self, rhs: Self) -> Bool {
        (lhs.location, lhs.message) < (rhs.location, rhs.message)
    }
}

/// What a program printed, or `nil` when it could not be started, failed, or was still running after five minutes.
func output(of arguments: [String]) -> Data? {
    let process = Process()
    process.executableURL = URL(filePath: "/usr/bin/env")
    process.arguments = arguments
    let output = Pipe()
    process.standardOutput = output
    guard (try? process.run()) != nil else { return nil }
    let limit = DispatchWorkItem { process.terminate() }
    DispatchQueue.global().asyncAfter(deadline: .now() + 300, execute: limit)
    let data = output.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    limit.cancel()
    return process.terminationReason == .exit && process.terminationStatus == 0 ? data : nil
}

enum ImportCheck {
    /// Matches an import declaration, at the start of a line or after a semicolon, and captures the top-level module
    /// name. Handles attributes (`@testable`, `@preconcurrency`), access levels (`public import`), kinds
    /// (`import struct`), a name in backticks and one on the next line.
    static let importPattern: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"(?:^|;)[ \t]*(?:@\w+(?:\([^)]*\))?[ \t]+)*"#
            + #"(?:(?:public|package|internal|fileprivate|private)[ \t]+)?"#
            + #"import\s+(?:(?:typealias|struct|class|enum|protocol|let|var|func)\s+)?`?([A-Za-z_][A-Za-z0-9_]*)"#,
        options: [.anchorsMatchLines]
    )

    static func run(root: URL) -> [Violation] {
        var violations: [Violation] = []
        let packagesURL = root.appending(path: "Packages")
        let packageNames = (try? FileManager.default.contentsOfDirectory(atPath: packagesURL.path)) ?? []
        var seenModules: Set<String> = []
        var manifests: [String: PackageManifest] = [:]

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
            manifests[packageName] = manifest
            violations += checkPackage(manifest, named: packageName, at: packageURL, location: location)
            for target in manifest.targets where target.type == "regular" || target.type == "executable" {
                seenModules.insert(target.name)
            }
            for target in manifest.targets where !target.isBinary {
                violations += checkTarget(target, in: manifest, packageURL: packageURL, packageName: packageName)
            }
        }
        violations += DependencyCheck.selfTest(root: root, packages: manifests)
        for (packageName, manifest) in manifests {
            violations += DependencyCheck.check(
                manifest,
                packageURL: packagesURL.appending(path: packageName),
                root: root,
                packages: manifests
            )
        }
        violations += DependencyCheck.checkOtherPackages(root: root, packages: manifests)
        violations += LinkedProductCheck.run(root: root, packages: manifests)

        for module in Set(ImportRules.sightImports.keys).subtracting(seenModules).sorted() {
            violations.append(Violation(
                location: "Scripts/check-imports.swift",
                message: "there is a rule for \(module) but no such module under Packages/"
            ))
        }

        for rule in ImportRules.folderRules where !rule.runsAsRoot {
            for file in swiftFiles(in: root.appending(path: rule.path)) {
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
        violations += BinaryArchiveCheck.check(manifest, packageName: packageName, location: location)
        violations += TestsFolderCheck.check(manifest, packageName: packageName, location: location)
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
        let sightAllowed = ImportRules.allowed(module, by: rule, inTests: isTest)
        let executables = Set(manifest.targets.filter { $0.type == "executable" }.map(\.name))
        let dependencyAllowed = isTest ? sightAllowed.union(executables) : sightAllowed
        let uiAllowed = ImportRules.uiImports[module] ?? []
        let outsideAllowed = ImportRules.outsideModules(of: module)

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
        /// Of the Sight modules that are not allowed, those that will be, each with what has to come first.
        var notYet: [String: String] = [:]
    }

    static func checkImports(in file: URL, root: URL, owner: String, allowed: Allowed) -> [Violation] {
        let path = relativePath(of: file, root: root)
        guard let text = try? String(contentsOf: file, encoding: .utf8) else {
            return [Violation(location: path, message: "could not read the file")]
        }
        return checkImports(in: text, readAs: path, owner: owner, allowed: allowed)
    }

    /// The refused imports of a file's text, read as the file at a path from the repository's root.
    static func checkImports(in text: String, readAs path: String, owner: String, allowed: Allowed) -> [Violation] {
        guard let pattern = importPattern else {
            return [Violation(location: path, message: "could not read the file")]
        }
        let knownModules = Set(ImportRules.sightImports.keys)
        let interface = allowed.interface.union(ImportRules.uiFileImports[path] ?? [])
        var violations: [Violation] = []
        let range = NSRange(text.startIndex..., in: text)
        for match in pattern.matches(in: text, range: range) {
            guard let nameRange = Range(match.range(at: 1), in: text) else { continue }
            let imported = String(text[nameRange])
            let line = text[..<nameRange.lowerBound].count(where: { $0 == "\n" }) + 1
            let location = "\(path):\(line)"
            if ImportRules.uiFrameworks.contains(imported) && !interface.contains(imported)
                || ImportRules.outsideModules.contains(imported) && !allowed.outside.contains(imported)
            {
                violations.append(Violation(location: location, message: "\(owner) may not import \(imported)"))
            } else if imported.hasPrefix("Sight"), !allowed.sight.contains(imported),
                      !(owner == "App" && path.hasPrefix("App/Live/") && imported == "SightFlows")
            {
                let known = allowed.notYet[imported].map { " yet: \($0)" } ?? ""
                let reason = knownModules.contains(imported) ? known : " (not a module under Packages/)"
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
        output(of: ["swift", "package", "dump-package", "--package-path", packageURL.path]).flatMap {
            try? JSONSerialization.jsonObject(with: $0) as? [String: Any]
        }.flatMap(manifest)
    }

    /// The manifest from SwiftPM's `dump-package` output.
    static func manifest(from json: [String: Any]) -> PackageManifest? {
        guard let name = json["name"] as? String,
              let dependencies = json["dependencies"] as? [[String: Any]],
              let targets = json["targets"] as? [[String: Any]]
        else {
            return nil
        }
        let localPaths = dependencies.compactMap { dependency -> String? in
            guard let fileSystem = dependency["fileSystem"] as? [[String: Any]] else { return nil }
            return fileSystem.first?["path"] as? String
        }
        let sourceControl = dependencies.compactMap { dependency -> (identity: String, revision: String?)? in
            guard let entry = (dependency["sourceControl"] as? [[String: Any]])?.first,
                  let identity = entry["identity"] as? String
            else { return nil }
            let requirement = entry["requirement"] as? [String: Any]
            return (identity, (requirement?["revision"] as? [String])?.first)
        }
        var products: [String: [String]] = [:]
        for product in json["products"] as? [[String: Any]] ?? [] {
            guard let productName = product["name"] as? String else { continue }
            products[productName] = product["targets"] as? [String] ?? []
        }
        return PackageManifest(
            name: name,
            localDependencyPaths: localPaths,
            otherDependencyCount: dependencies.count - localPaths.count,
            sourceControl: sourceControl,
            products: products,
            targets: targets.compactMap(parseTarget)
        )
    }

    /// A target dependency is `{"product": [name, package, …]}`, `{"byName": [name, …]}`
    /// or `{"target": [name, …]}`. The first element is the module name in each case.
    static func parseTarget(_ json: [String: Any]) -> ManifestTarget? {
        guard let name = json["name"] as? String, let type = json["type"] as? String else { return nil }
        let kinds: [(key: String, kind: DeclaredDependency.Kind)] = [
            ("product", .product), ("byName", .byName), ("target", .target),
        ]
        let declared = (json["dependencies"] as? [[String: Any]] ?? []).compactMap { dependency in
            for (key, kind) in kinds {
                if let values = dependency[key] as? [Any], let first = values.first as? String {
                    let package = kind == .product && values.count > 1 ? values[1] as? String : nil
                    return DeclaredDependency(kind: kind, name: first, package: package)
                }
            }
            return nil
        }
        return ManifestTarget(
            name: name,
            type: type,
            path: json["path"] as? String,
            dependencies: declared.map(\.name),
            declared: declared,
            sources: json["sources"] as? [String],
            exclude: json["exclude"] as? [String] ?? [],
            url: json["url"] as? String,
            checksum: json["checksum"] as? String
        )
    }
}

/// That each interface framework is imported only where `ImportRules` lets it be. A fixture of deliberate mistakes that
/// is never built has a line for each framework, marked with the places it passes in, and is read as a source of every
/// module and of every folder with a rule of its own.
enum InterfaceImportCheck {
    static let fixture = "Scripts/fixtures/interface-imports-violations.swift"
    static let mark = "// expect: passes in"
    static let passesInSightUI = "passes in SightUI"
    static let passesInTheApp = "passes in the app"

    static func run(root: URL) -> [Violation] {
        guard let text = try? String(contentsOf: root.appending(path: fixture), encoding: .utf8) else {
            return [Violation(location: fixture, message: "could not read the fixture")]
        }
        let marked = FileImportCheck.lines(of: text, marked: mark)
        var problems: [Violation] = []
        if marked.count != ImportRules.uiFrameworks.count {
            problems.append(Violation(location: fixture, message: "an interface framework has no line of its own"))
        }
        for module in ImportRules.sightImports.keys.sorted() {
            let allowed = ImportCheck.Allowed(
                sight: ["SightCore"], interface: ImportRules.uiImports[module] ?? [], outside: []
            )
            let passing = module == "SightUI" ? FileImportCheck.lines(of: text, marked: passesInSightUI) : []
            let path = "Packages/\(module)/Sources/\(module)/Fixture.swift"
            problems += check(text, readAs: path, allowed: allowed, refused: marked.subtracting(passing))
        }
        for rule in ImportRules.folderRules {
            let passing = rule.interface.isEmpty ? [] : FileImportCheck.lines(of: text, marked: passesInTheApp)
            let path = "\(rule.path)/Fixture.swift"
            problems += check(text, readAs: path, allowed: rule.allowed, refused: marked.subtracting(passing))
        }
        if problems.isEmpty {
            print("Refused the \(marked.count) deliberate lines in \(fixture) wherever they may not stand.")
        }
        return problems
    }

    /// Checks that the rule refuses exactly these lines of the fixture, read as a file at a path.
    private static func check(
        _ text: String, readAs path: String, allowed: ImportCheck.Allowed, refused: Set<Int>
    ) -> [Violation] {
        let violations = ImportCheck.checkImports(in: text, readAs: path, owner: path, allowed: allowed)
        let found = Set(violations.compactMap { $0.location.split(separator: ":").last.flatMap { Int($0) } })
        return refused.symmetricDifference(found).sorted().map { line in
            let what = found.contains(line) ? "refused" : "missed"
            let message = "read as \(path), the import rule \(what) this line"
            return Violation(location: "\(fixture):\(line)", message: message)
        }
    }
}

/// That the exceptions for named files (`ImportRules.uiFileImports`) reach those files and AppKit, and nothing else. A
/// fixture of deliberate mistakes that is never built is read as each file, where only AppKit passes beside what
/// SightUI may import anywhere, and as files that are none of them, where AppKit is refused as well. It fails, too, if
/// a file does not exist: an exception nobody uses is taken out.
enum FileImportCheck {
    static let fixture = "Scripts/fixtures/window-test-imports-violations.swift"
    /// How the fixture marks a line that passes in the named files and is refused in any other.
    static let passesInFileMark = "// expect: passes in the named files"

    /// Files the exceptions must not reach: their names in another folder, in SightUI's sources and in another package;
    /// other test files of SightUI, two with a name that starts the same; and their paths in another spelling.
    static let elsewhere = [
        "Packages/SightUI/Tests/SightUITests/Support/AccessibilityTree.swift",
        "Packages/SightUI/Tests/AccessibilityTree.swift",
        "Packages/SightUI/Sources/SightUI/Components/AccessibilityTree.swift",
        "Packages/SightPresentation/Tests/SightPresentationTests/AccessibilityTree.swift",
        "Packages/SightUI/Tests/SightUITests/HostedProcess.swift",
        "Packages/SightUI/Tests/SightUITests/AccessibilityTree+More.swift",
        "packages/sightui/tests/sightuitests/accessibilitytree.swift",
        "Packages/SightUI/Tests/SightUITests/Support/GlanceWindowTests.swift",
        "Packages/SightUI/Tests/GlanceWindowTests.swift",
        "Packages/SightUI/Sources/SightUI/Glance/GlanceWindowTests.swift",
        "Packages/SightPresentation/Tests/SightPresentationTests/GlanceWindowTests.swift",
        "Packages/SightUI/Tests/SightUITests/GlanceViewTests.swift",
        "Packages/SightUI/Tests/SightUITests/GlanceWindowTests+More.swift",
        "Packages/SightUI/Sources/SightUI/Glance/GlanceView.swift",
        "packages/sightui/tests/sightuitests/glancewindowtests.swift",
    ]

    static func run(root: URL) -> [Violation] {
        guard let text = try? String(contentsOf: root.appending(path: fixture), encoding: .utf8) else {
            return [Violation(location: fixture, message: "could not read the fixture")]
        }
        let refusedEverywhere = lines(of: text, marked: SamplingCheck.mark)
        let refusedElsewhere = refusedEverywhere.union(lines(of: text, marked: passesInFileMark))
        var problems: [Violation] = []
        if refusedEverywhere.isEmpty || refusedElsewhere == refusedEverywhere {
            problems.append(Violation(location: fixture, message: "the fixture lacks a marked line of either kind"))
        }
        for file in ImportRules.uiFileImports.keys.sorted() {
            if !FileManager.default.fileExists(atPath: root.appending(path: file).path) {
                problems.append(Violation(location: file, message: "an import exception names a file that is missing"))
            }
            problems += check(text, readAs: file, refused: refusedEverywhere)
        }
        for file in elsewhere {
            problems += check(text, readAs: file, refused: refusedElsewhere)
        }
        if problems.isEmpty {
            print("Refused all \(refusedElsewhere.count) deliberate lines in \(fixture), "
                + "but AppKit in the \(ImportRules.uiFileImports.count) files that may import it.")
        }
        return problems
    }

    /// Checks that the rule refuses exactly these lines of the fixture, read as a file of SightUI's tests at a path.
    static func check(_ text: String, readAs path: String, refused: Set<Int>) -> [Violation] {
        let allowed = ImportCheck.Allowed(
            sight: ["SightCore", "SightUI"],
            interface: ImportRules.uiImports["SightUI"] ?? [],
            outside: []
        )
        let violations = ImportCheck.checkImports(in: text, readAs: path, owner: "SightUI", allowed: allowed)
        let found = Set(violations.compactMap { $0.location.split(separator: ":").last.flatMap { Int($0) } })
        return refused.subtracting(found).sorted().map {
            Violation(location: "\(fixture):\($0)", message: "read as \(path), the import rule missed this line")
        } + found.subtracting(refused).sorted().map {
            Violation(location: "\(fixture):\($0)", message: "read as \(path), the import rule refused this line")
        }
    }

    /// The numbers of the lines that hold a mark.
    static func lines(of text: String, marked mark: String) -> Set<Int> {
        Set(text.components(separatedBy: "\n").enumerated().compactMap { offset, line in
            line.contains(mark) ? offset + 1 : nil
        })
    }
}

/// That the app may import every Sight module but those it may not import yet (`ImportRules.notYetInTheApp`). A fixture
/// of deliberate mistakes that is never built is read as a file of the app's: it names every Sight module, and the
/// rule must refuse exactly the marked lines, each with what has to come first.
enum AppImportCheck {
    static let fixture = "Scripts/fixtures/app-imports-violations.swift"
    static let folder = "App"

    static func run(root: URL) -> [Violation] {
        guard let text = try? String(contentsOf: root.appending(path: fixture), encoding: .utf8),
              let rule = ImportRules.folderRules.first(where: { $0.path == folder })
        else {
            return [Violation(location: fixture, message: "could not read the fixture, or the app has no rule")]
        }
        let marked = FileImportCheck.lines(of: text, marked: SamplingCheck.mark)
        let violations = ImportCheck.checkImports(
            in: text, readAs: "\(folder)/Fixture.swift", owner: folder, allowed: rule.allowed
        )
        let found = Set(violations.compactMap { $0.location.split(separator: ":").last.flatMap { Int($0) } })
        var problems = marked.symmetricDifference(found).sorted().map { line in
            let what = found.contains(line) ? "refused" : "missed"
            return Violation(location: "\(fixture):\(line)", message: "read as the app's, the rule \(what) this line")
        }
        for (module, reason) in ImportRules.notYetInTheApp.sorted(by: { $0.key < $1.key })
            where !violations.contains(where: { $0.message == "\(folder) may not import \(module) yet: \(reason)" })
        {
            problems.append(Violation(location: fixture, message: "no line shows that \(module) is refused, and why"))
        }
        let named = Set(text.components(separatedBy: "\n").compactMap { line in
            line.hasPrefix("import ") ? line.split(separator: " ").dropFirst().first.map(String.init) : nil
        })
        for module in ImportRules.sightImports.keys.sorted() where !named.contains(module) {
            problems.append(Violation(location: fixture, message: "\(module) has no line of its own"))
        }
        for path in ["App/Live/Fixture.swift", "App/Lively/Fixture.swift", "App/Other/Live/Fixture.swift"] {
            let allowed = ImportCheck.checkImports(
                in: "import SightFlows", readAs: path, owner: folder, allowed: rule.allowed
            ).isEmpty
            if allowed != (path == "App/Live/Fixture.swift") {
                problems.append(Violation(location: path, message: "Only App/Live/ may import SightFlows"))
            }
        }
        problems += readAsTheTests(text, refusedInTheApp: marked)
        if problems.isEmpty {
            print("Refused what the app and its tests may not import in \(fixture), and no other Sight module.")
        }
        return problems
    }

    /// The tests of the app's own code: refused is what the app may not import, and the lines marked for them.
    static let tests = "Tests/App"
    static let markInTheTests = "// expect in the app's tests: refused"

    private static func readAsTheTests(_ text: String, refusedInTheApp: Set<Int>) -> [Violation] {
        guard let rule = ImportRules.folderRules.first(where: { $0.path == tests }) else {
            return [Violation(location: fixture, message: "the tests of the app have no rule")]
        }
        let own = FileImportCheck.lines(of: text, marked: markInTheTests)
        guard !own.isEmpty else {
            return [Violation(location: fixture, message: "no line shows what the tests of the app may not import")]
        }
        let violations = ImportCheck.checkImports(
            in: text, readAs: "\(tests)/Fixture.swift", owner: tests, allowed: rule.allowed
        )
        let found = Set(violations.compactMap { $0.location.split(separator: ":").last.flatMap { Int($0) } })
        return refusedInTheApp.union(own).symmetricDifference(found).sorted().map { line in
            let message = "read as the app's tests, the rule \(found.contains(line) ? "refused" : "missed") this line"
            return Violation(location: "\(fixture):\(line)", message: message)
        }
    }
}

/// That what SightStore's tests may import beside the store, and SightSampling's beside the sampler
/// (`ImportRules.testImports`), stays with those tests, and that nothing leads back from there. For each of the two, a
/// fixture of deliberate mistakes that is never built is read as a source and as a test of each of three modules. Each
/// of its marked lines names the places it must be refused in, and it must pass in the others.
enum TestImportCheck {
    static let mark = "// refused in "

    /// The module whose tests may import more, the fixture that shows it, and the modules the fixture is read as.
    static let cases = [
        (
            module: "SightStore",
            fixture: "Scripts/fixtures/test-imports-violations.swift",
            readAs: ["SightStore", "SightExplain", "SightDemo"]
        ),
        (
            module: "SightSampling",
            fixture: "Scripts/fixtures/sampling-test-imports-violations.swift",
            readAs: ["SightSampling", "SightSamplingLive", "SightActorsSessions"]
        ),
    ]

    static func run(root: URL) -> [Violation] {
        cases.flatMap { check($0.fixture, of: $0.module, readAs: $0.readAs, root: root) }
    }

    static func check(_ fixture: String, of widened: String, readAs modules: [String], root: URL) -> [Violation] {
        guard let text = try? String(contentsOf: root.appending(path: fixture), encoding: .utf8) else {
            return [Violation(location: fixture, message: "could not read the fixture")]
        }
        let marked = text.components(separatedBy: "\n").enumerated().compactMap { offset, line in
            line.range(of: mark).map { (number: offset + 1, places: String(line[$0.upperBound...])) }
        }
        var problems: [Violation] = []
        for module in modules {
            guard let rule = ImportRules.sightImports[module] else {
                problems.append(Violation(location: fixture, message: "\(module) has no import rule"))
                continue
            }
            for isTest in [false, true] {
                let place = "\(module)'s \(isTest ? "tests" : "sources")"
                let refused = Set(marked.filter { $0.places.contains(place) }.map(\.number))
                if refused.isEmpty, !(isTest && module == widened) {
                    problems.append(Violation(location: fixture, message: "no line is refused in \(place)"))
                }
                // As `ImportCheck.checkTarget` reads a file of a target.
                let allowed = ImportCheck.Allowed(
                    sight: ImportRules.allowed(module, by: rule, inTests: isTest).union([module]),
                    interface: [],
                    outside: []
                )
                let found = Set(ImportCheck.checkImports(in: text, readAs: fixture, owner: module, allowed: allowed)
                    .compactMap { $0.location.split(separator: ":").last.flatMap { Int($0) } })
                problems += refused.symmetricDifference(found).sorted().map { line in
                    let what = found.contains(line) ? "refused" : "missed"
                    let message = "read as one of \(place), the import rule \(what) this line"
                    return Violation(location: "\(fixture):\(line)", message: message)
                }
            }
        }
        if problems.isEmpty {
            print("Refused the \(marked.count) deliberate lines in \(fixture) wherever they may not stand.")
        }
        return problems
    }
}

/// Third-party packages: only those `ImportRules.outsidePackages` lists for the package, each pinned to its commit, in
/// the manifest and, with the expected address, in the committed Package.resolved, so a build anywhere fetches the same
/// code. A version is refused, an exact one too: it is a tag, which can be moved, and Xcode, building the app, goes by
/// the manifest and not by the record beside it.
/// First the rule runs on made-up manifests and records, each with one deliberate mistake, and fails unless it refuses
/// each of them and lets the right one through. That the app was built from that commit, Scripts/check-app-packages
/// looks at.
enum OutsideDependencyCheck {
    static func check(_ manifest: PackageManifest, packageName: String, packageURL: URL) -> [Violation] {
        let record = try? Data(contentsOf: packageURL.appending(path: "Package.resolved"))
        return refusals(of: manifest, packageName: packageName, record: record)
            .map { Violation(location: "Packages/\(packageName)/Package.swift", message: $0) }
    }

    /// What the rule finds wrong with a manifest and the record beside it.
    static func refusals(of manifest: PackageManifest, packageName: String, record: Data?) -> [String] {
        let allowed = ImportRules.outsidePackages[packageName] ?? []
        var messages: [String] = []
        for dependency in manifest.sourceControl {
            guard let rule = allowed.first(where: { $0.identity == dependency.identity }) else {
                messages
                    .append("depends on \(dependency.identity), outside Packages/; add it with its ticket and a rule")
                continue
            }
            if dependency.revision != rule.revision {
                messages.append("pins \(dependency.identity) to something other than \(name(of: rule))")
            }
            messages += checkResolved(rule, record: record)
        }
        if manifest.otherDependencyCount > manifest.sourceControl.count {
            messages.append("depends on a package outside Packages/ that is not from source control")
        }
        return messages
    }

    static func checkResolved(_ rule: ImportRules.OutsidePackage, record: Data?) -> [String] {
        guard let record,
              let json = try? JSONSerialization.jsonObject(with: record) as? [String: Any],
              let pins = json["pins"] as? [[String: Any]]
        else {
            return ["has no readable Package.resolved beside it; commit it with the dependency"]
        }
        let pin = pins.first { $0["identity"] as? String == rule.identity }
        let state = pin?["state"] as? [String: Any]
        guard pin?["location"] as? String == rule.url, state?["revision"] as? String == rule.revision else {
            return ["Package.resolved does not pin \(rule.identity) to \(name(of: rule)) from \(rule.url)"]
        }
        return []
    }

    private static func name(of rule: ImportRules.OutsidePackage) -> String {
        "the commit \(rule.revision) (release \(rule.version))"
    }

    /// A made-up package: what its manifest asks for, as `swift package dump-package` gives it, the pins in the record
    /// beside it (`nil`: no record), and whether the rule lets it through.
    struct Case {
        let name: String
        let requirement: [String: Any]
        let pins: [[String: Any]]?
        let passes: Bool
    }

    static func cases(_ rule: ImportRules.OutsidePackage) -> [Case] {
        let other = rule.revision.dropLast() + (rule.revision.hasSuffix("0") ? "1" : "0")
        let elsewhere = rule.url.replacingOccurrences(of: "/github.com/", with: "/example.com/")
        let pinned: [String: Any] = ["revision": [rule.revision]]
        func pin(_ changes: [String: Any] = [:]) -> [String: Any] {
            ["identity": rule.identity, "location": rule.url, "state": ["revision": rule.revision]]
                .merging(changes) { $1 }
        }
        let requirements: [(name: String, requirement: [String: Any])] = [
            ("another commit", ["revision": [other]]),
            ("the commit cut short", ["revision": [String(rule.revision.prefix(12))]]),
            ("the exact version", ["exact": [rule.version]]),
            ("a range", ["range": [["lowerBound": rule.version, "upperBound": "999.0.0"]]]),
            ("a branch", ["branch": ["master"]]),
        ]
        let records: [(name: String, pins: [[String: Any]]?)] = [
            ("another commit", [pin(["state": ["revision": other]])]),
            ("another commit under the release's number", [
                pin(["state": ["revision": other, "version": rule.version]]),
            ]),
            ("another address", [pin(["location": elsewhere])]),
            ("no pin", []),
            ("no file", nil),
        ]
        return [Case(name: "the pinned commit in both", requirement: pinned, pins: [pin()], passes: true)]
            + requirements.map {
                Case(name: "\($0.name) in the manifest", requirement: $0.requirement, pins: [pin()], passes: false)
            }
            + records.map {
                Case(name: "\($0.name) in the record", requirement: pinned, pins: $0.pins, passes: false)
            }
    }

    static func selfTest() -> [Violation] {
        var refused = 0
        var problems: [String] = []
        for (package, rules) in ImportRules.outsidePackages.sorted(by: { $0.key < $1.key }) {
            for rule in rules {
                for test in cases(rule) {
                    let dependency: [String: Any] = ["identity": rule.identity, "requirement": test.requirement]
                    let manifest = ImportCheck.manifest(from: [
                        "name": package,
                        "dependencies": [["sourceControl": [dependency]]],
                        "targets": [[String: Any]](),
                    ])
                    let record = test.pins.flatMap { try? JSONSerialization.data(withJSONObject: ["pins": $0]) }
                    let passed = manifest.map { refusals(of: $0, packageName: package, record: record).isEmpty }
                    refused += test.passes ? 0 : 1
                    if passed != test.passes {
                        let what = test.passes ? "refused" : "let through"
                        problems.append("the rule for third-party packages \(what) \(rule.identity): \(test.name)")
                    }
                }
            }
        }
        if problems.isEmpty {
            print("Refused all \(refused) deliberate pins of a third-party package.")
        }
        return problems.map { Violation(location: "Scripts/check-imports.swift", message: $0) }
    }
}

/// Built code: a package holds the archives `ImportRules.binaryArchives` lists for it, all of them and no other, each
/// at the address and with the SHA-256 listed. SwiftPM refuses an archive whose bytes have another digest, so a file
/// that is changed at that address stops the build, and a digest that is changed in the manifest alone, or here alone,
/// stops this check. One that is changed in both is for the maintainer to see (docs/engineering/updates.md §2.1).
/// First the rule runs on made-up manifests, each with one deliberate mistake, and fails unless it refuses each of them
/// and lets the right one through. What it does not see: what the archive holds, which the package's own tests list.
enum BinaryArchiveCheck {
    static func check(_ manifest: PackageManifest, packageName: String, location: String) -> [Violation] {
        let rules = ImportRules.binaryArchives[packageName] ?? []
        let archives = manifest.targets.filter(\.isBinary)
        var messages: [String] = []
        for archive in archives {
            guard let rule = rules.first(where: { $0.target == archive.name }) else {
                messages.append("holds the built code \(archive.name); add it with its ticket and a rule")
                continue
            }
            guard let url = archive.url, let checksum = archive.checksum else {
                messages.append("holds \(archive.name) from the disk, not from \(rule.url)")
                continue
            }
            if url != rule.url {
                messages.append("fetches \(archive.name) from somewhere other than \(rule.url)")
            }
            if checksum != rule.checksum {
                messages.append("pins \(archive.name) to a SHA-256 other than \(rule.checksum)")
            }
        }
        for rule in rules where !archives.contains(where: { $0.name == rule.target }) {
            messages.append("does not hold \(rule.target) as a binary target, which there is a rule for")
        }
        return messages.map { Violation(location: location, message: $0) }
    }

    /// A made-up manifest: which package it is read as, its binary targets as `swift package dump-package` gives them,
    /// and how many times the rule must refuse it.
    struct Case {
        let name: String
        let package: String
        let archives: [[String: Any]]
        let refusals: Int
    }

    static func cases(_ rule: ImportRules.BinaryArchive, in package: String) -> [Case] {
        func archive(_ changes: [String: Any?] = [:]) -> [String: Any] {
            var target: [String: Any?] = ["name": rule.target, "url": rule.url, "checksum": rule.checksum]
            target.merge(changes) { $1 }
            return target.compactMapValues(\.self)
        }
        let oneOff = rule.checksum.dropLast() + (rule.checksum.hasSuffix("0") ? "1" : "0")
        return [
            Case(name: "the archive as it is pinned", package: package, archives: [archive()], refusals: 0),
            Case(name: "another digest by one character", package: package, archives: [
                archive(["checksum": String(oneOff)]),
            ], refusals: 1),
            Case(name: "another address", package: package, archives: [
                archive(["url": rule.url.replacingOccurrences(of: "/github.com/", with: "/example.com/")]),
            ], refusals: 1),
            Case(name: "the pinned address with a query", package: package, archives: [
                archive(["url": rule.url + "?mirror=1"]),
            ], refusals: 1),
            Case(name: "a file on the disk", package: package, archives: [
                archive(["url": nil as Any?, "checksum": nil as Any?, "path": "Sparkle.xcframework"]),
            ], refusals: 1),
            Case(name: "a second archive beside it", package: package, archives: [
                archive(), archive(["name": "FixtureKit"]),
            ], refusals: 1),
            Case(name: "no archive where there is a rule", package: package, archives: [], refusals: 1),
            Case(name: "the pinned archive in another package", package: "SightCore", archives: [
                archive(),
            ], refusals: 1),
            Case(name: "the pinned archive in the probe tool", package: "Scripts/probe", archives: [
                archive(),
            ], refusals: 1),
        ]
    }

    static func selfTest() -> [Violation] {
        let location = "Scripts/check-imports.swift"
        var problems: [Violation] = []
        var refused = 0
        for (package, rules) in ImportRules.binaryArchives.sorted(by: { $0.key < $1.key }) {
            for test in rules.flatMap({ cases($0, in: package) }) {
                let json: [String: Any] = [
                    "name": test.package,
                    "dependencies": [[String: Any]](),
                    "targets": test.archives.map { $0.merging(["type": "binary"]) { $1 } },
                ]
                guard let manifest = ImportCheck.manifest(from: json) else {
                    problems.append(Violation(location: location, message: "could not read the case \(test.name)"))
                    continue
                }
                let found = check(manifest, packageName: test.package, location: location).count
                refused += test.refusals
                if found != test.refusals {
                    problems.append(Violation(
                        location: location,
                        message: "the rule for built code refused \(test.name) \(found) time(s), not \(test.refusals)"
                    ))
                }
            }
        }
        if refused == 0 {
            problems.append(Violation(location: location, message: "the rule for built code has no case to refuse"))
        } else if problems.isEmpty {
            print("Refused all \(refused) deliberate manifests with built code.")
        }
        return problems
    }
}

/// That third-party modules, and the Sight modules that link third-party code, are imported only where `ImportRules`
/// lets them be. A fixture of deliberate mistakes that is never built has a line for each, marked with the places it
/// passes in, and is read as a source of every module and of every folder with a rule of its own.
enum OutsideImportCheck {
    static let fixture = "Scripts/fixtures/outside-imports-violations.swift"
    static let mark = "// expect: passes in"

    static func run(root: URL) -> [Violation] {
        guard let text = try? String(contentsOf: root.appending(path: fixture), encoding: .utf8) else {
            return [Violation(location: fixture, message: "could not read the fixture")]
        }
        let marked = FileImportCheck.lines(of: text, marked: mark)
        let named = Set(text.components(separatedBy: "\n").filter { $0.contains(mark) }.compactMap { line in
            line.split(separator: " ").drop { $0 != "import" }.dropFirst().first.map(String.init)
        })
        var problems: [Violation] = []
        if named != ImportRules.outsideModules.union(ImportRules.modulesWithOutsideCode) {
            problems.append(Violation(
                location: fixture,
                message: "the fixture needs a line for each third-party module and each module that links one, no other"
            ))
        }
        for (module, sight) in ImportRules.sightImports {
            let allowed = ImportCheck.Allowed(
                sight: sight.union([module, "SightCore"]),
                interface: ImportRules.uiImports[module] ?? [],
                outside: ImportRules.outsideModules(of: module)
            )
            let path = "Packages/\(module)/Sources/\(module)/Fixture.swift"
            problems += check(text, readAs: path, allowed: allowed, passing: module, marked: marked)
        }
        for rule in ImportRules.folderRules {
            problems += check(
                text, readAs: "\(rule.path)/Fixture.swift", allowed: rule.allowed, passing: rule.path, marked: marked
            )
        }
        if problems.isEmpty {
            print("Refused the \(marked.count) deliberate lines in \(fixture) wherever they may not stand.")
        }
        return problems
    }

    /// Checks that the rule refuses exactly the marked lines whose mark does not name the place the text is read as.
    private static func check(
        _ text: String, readAs path: String, allowed: ImportCheck.Allowed, passing place: String, marked: Set<Int>
    ) -> [Violation] {
        let lines = text.components(separatedBy: "\n")
        let refused = marked.filter { number in
            let places = lines[number - 1].components(separatedBy: mark).last ?? ""
            return !places.split(whereSeparator: { " ,".contains($0) }).contains(Substring(place))
        }
        let violations = ImportCheck.checkImports(in: text, readAs: path, owner: path, allowed: allowed)
        let found = Set(violations.compactMap { $0.location.split(separator: ":").last.flatMap { Int($0) } })
        return refused.symmetricDifference(found).sorted().map { line in
            let what = found.contains(line) ? "refused" : "missed"
            return Violation(
                location: "\(fixture):\(line)", message: "read as \(path), the import rule \(what) this line"
            )
        }
    }
}

/// Every link in a folder with a rule (`ImportRules.folderRules`) or in a package, and the folder itself if it is one.
/// Xcode and SwiftPM compile what a link leads to, and this script reads only the folder's own files, so a link there
/// would bring in code that nobody read. First the rule runs on a made-up tree of files and links in a temporary
/// folder, and fails unless it refuses exactly the links that count; `RootCodeCheck` proves it on a tree of root code.
enum LinkCheck {
    /// The folder SwiftPM builds a package in. It holds links of its own, and SwiftPM compiles nothing in it.
    static let buildFolder = ".build"

    static func run(root: URL) -> [Violation] {
        selfTest() + look(in: root)
    }

    /// The folders of code that does not run as root, whose links `RootCodeCheck` asks for, and every package that this
    /// script reads.
    static func look(in root: URL) -> [Violation] {
        let packages = ["Packages"] + DependencyCheck.otherPackageFolders(root: root)
        return ImportRules.folderRules.filter { !$0.runsAsRoot }.flatMap { rule in
            refused(in: root.appending(path: rule.path), root: root)
        } + packages.flatMap { refused(in: root.appending(path: $0), root: root, isPackage: true) }
    }

    static func refused(in folder: URL, root: URL, isPackage: Bool = false) -> [Violation] {
        var links = isLink(folder) ? [folder] : []
        let inside = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)
        while let file = inside?.nextObject() as? URL {
            let isBuilt = isPackage && file.lastPathComponent == buildFolder
            if !isLink(file) {
                // Asked of a link, this would leave out what stands beside it.
                if isBuilt {
                    inside?.skipDescendants()
                }
            } else if !isBuilt {
                links.append(file)
            }
        }
        return links.map { link in
            Violation(
                location: ImportCheck.relativePath(of: link, root: root),
                message: "is a link: the build compiles what it leads to, which is not read here. Put the file "
                    + "itself in the folder"
            )
        }
    }

    /// Links in a made-up tree, each with what it leads to: a folder, a file, a whole package, one in a package that is
    /// not under Packages/, and one in a folder of the app's that only SwiftPM would leave out.
    static let wrongLinks = [
        "App/Linked": "Elsewhere", "App/.build/Linked": "Elsewhere",
        "Packages/Made/Sources/Made/Far.swift": "Elsewhere/Far.swift",
        "Packages/Made/Sources/Made/Linked": "Elsewhere", "Packages/Whole": "Elsewhere",
        "Scripts/probe/Sources": "Elsewhere",
    ]
    /// Links of SwiftPM's own, and a person's who builds somewhere else.
    static let rightLinks = ["Packages/Right/.build/debug": "Elsewhere", "Packages/Made/.build": "Elsewhere"]

    static func selfTest() -> [Violation] {
        let location = "Scripts/check-imports.swift"
        let manager = FileManager.default
        let tree = manager.temporaryDirectory.appending(path: "sight-links-\(UUID().uuidString)")
        defer { try? manager.removeItem(at: tree) }
        let files = [
            "Elsewhere/Far.swift", "App/.build/Made.swift", "Packages/Made/Sources/Made/Made.swift",
            "Packages/Right/.build/made", "Scripts/probe/Package.swift",
        ]
        do {
            for file in files {
                let made = tree.appending(path: file)
                try manager.createDirectory(at: made.deletingLastPathComponent(), withIntermediateDirectories: true)
                try Data("import SightCore\n".utf8).write(to: made)
            }
            for (link, target) in Array(wrongLinks) + Array(rightLinks) {
                try manager.createSymbolicLink(
                    at: tree.appending(path: link), withDestinationURL: tree.appending(path: target)
                )
            }
        } catch {
            return [Violation(location: location, message: "could not make the made-up tree of links")]
        }
        let found = look(in: tree).map(\.location).sorted()
        guard found == wrongLinks.keys.sorted() else {
            return [Violation(location: location, message: "the link rule refused \(found) in the made-up tree")]
        }
        print("Refused all \(found.count) deliberate links in packages and in App/.")
        return []
    }

    static func isLink(_ file: URL) -> Bool {
        (try? FileManager.default.attributesOfItem(atPath: file.path))?[.type] as? FileAttributeType
            == .typeSymbolicLink
    }
}

/// Code that runs as root, or will: the system extensions and the helper (`ImportRules.folderRules`). It is our code
/// only (CLAUDE.md hard rules 3 and 9), so its files import the Sight modules their folder's rule allows, the interface
/// frameworks it allows and the system modules `DependencyCheck` lists, and no other module, known here or not. The
/// imports are read in the code with its comments and strings taken out, and an `import` the check cannot read is
/// refused. Such a folder may hold Swift files, a few kinds of file that no compiler takes (`otherEndings`), and plain
/// folders. Everything else is refused, whatever it is: the project compiles many kinds of file, and what they bring in
/// is not read here. So is a link, to a file or a folder: the project compiles what it leads to.
/// First the rule runs on a fixture that is never built, read as a file of each such folder, and fails unless it
/// refuses exactly the lines marked there; and on a made-up tree of files, folders and links in a temporary folder.
/// The spikes' root code is not read here: Scripts/check-watch-only and Scripts/check-notify-only pin each file of it.
enum RootCodeCheck {
    static let fixture = "Scripts/fixtures/root-imports-violations.swift"
    /// The endings a file may have beside `swift`. The project compiles none of them.
    static let otherEndings: Set<String> = ["entitlements", "md", "plist"]
    /// A file macOS leaves in a folder that was open in a window. Git ignores it, and XcodeGen leaves it out.
    static let leftBySystem = ".DS_Store"

    static var rules: [ImportRules.FolderRule] {
        ImportRules.folderRules.filter(\.runsAsRoot)
    }

    static func run(root: URL) -> [Violation] {
        selfTest(root: root) + treeSelfTest() + look(in: root)
    }

    /// What is refused in the folders of root code under `root`. A folder that does not exist yet holds nothing.
    static func look(in root: URL) -> [Violation] {
        var violations: [Violation] = []
        // A folder inside another one's is read once, under its own rule.
        for folder in Set(rules.compactMap { $0.path.split(separator: "/").first.map(String.init) }).sorted() {
            let folderURL = root.appending(path: folder)
            violations += LinkCheck.refused(in: folderURL, root: root)
            let files = FileManager.default.enumerator(at: folderURL, includingPropertiesForKeys: nil)
            for file in files?.compactMap({ $0 as? URL }) ?? [] where !LinkCheck.isLink(file) {
                violations += refused(file, readAs: ImportCheck.relativePath(of: file, root: root))
            }
        }
        return violations
    }

    static func refused(_ file: URL, readAs path: String) -> [Violation] {
        guard let isFolder = try? file.resourceValues(forKeys: [.isDirectoryKey]).isDirectory,
              let rule = ImportRules.folderRule(for: path)
        else {
            return [Violation(location: path, message: "could not read the file, or it has no import rule")]
        }
        let ending = file.pathExtension
        if isFolder ? ending.isEmpty : otherEndings.contains(ending) || file.lastPathComponent == leftBySystem {
            return []
        }
        guard !isFolder, ending == "swift" else {
            return [Violation(
                location: path,
                message: "is no Swift file, and no kind of file that a folder of root code may hold: the project may "
                    + "compile it, and what it brings in is not read here. If it is meant, its ending goes into "
                    + "`RootCodeCheck.otherEndings` in Scripts/check-imports.swift if no compiler takes it. If one "
                    + "does, `RootCodeCheck` needs a rule there for what such a file may bring in"
            )]
        }
        return (try? String(contentsOf: file, encoding: .utf8)).map { refused(in: $0, readAs: path, rule: rule) }
            ?? [Violation(location: path, message: "could not read the file")]
    }

    /// The imports a file of a root folder may not make, and those this script cannot read.
    static func refused(in text: String, readAs path: String, rule: ImportRules.FolderRule) -> [Violation] {
        let code = SourceCleaner.clean(text, keepingStrings: false)
        let system = DependencyCheck.systemModules.subtracting(ImportRules.uiFrameworks)
        let allowed = rule.sight.union(rule.interface).union(system)
        guard let pattern = ImportCheck.importPattern,
              let word = try? NSRegularExpression(pattern: #"\bimport\b"#)
        else {
            return [Violation(location: path, message: "could not read the imports")]
        }
        let everything = NSRange(code.startIndex..., in: code)
        let readable = pattern.matches(in: code, range: everything).map(\.range)
        let unreadable = word.matches(in: code, range: everything).map(\.range).filter { found in
            !readable.contains { NSIntersectionRange($0, found).length > 0 }
        }
        return SamplingCheck.refusedImports(in: code, allowed: allowed).map { line in
            Violation(
                location: "\(path):\(line.number)",
                message: "\(rule.path) may not import \(line.module): its code runs as root, and is our code only"
            )
        } + unreadable.compactMap { found in
            Range(found, in: code).map { range in
                Violation(
                    location: "\(path):\(DemoCheck.line(of: range.lowerBound, in: code))",
                    message: "an import this check cannot read, in code that runs as root"
                )
            }
        }
    }

    static func selfTest(root: URL) -> [Violation] {
        guard let text = try? String(contentsOf: root.appending(path: fixture), encoding: .utf8) else {
            return [Violation(location: fixture, message: "could not read the fixture")]
        }
        let marked = FileImportCheck.lines(of: text, marked: SamplingCheck.mark)
        var problems: [Violation] = []
        for outside in ImportRules.outsideModules.union(ImportRules.modulesWithOutsideCode).sorted()
            where !text.contains("\nimport \(outside) \(SamplingCheck.mark)")
        {
            problems.append(Violation(location: fixture, message: "the fixture has no line for \(outside)"))
        }
        for rule in rules {
            let path = "\(rule.path)/Fixture.swift"
            let found = Set(refused(in: text, readAs: path, rule: rule).compactMap {
                $0.location.split(separator: ":").last.flatMap { Int($0) }
            })
            problems += marked.symmetricDifference(found).sorted().map { line in
                let what = found.contains(line) ? "refused" : "missed"
                return Violation(location: "\(fixture):\(line)", message: "read as \(path), the root rule \(what) it")
            }
        }
        let folders = [
            "Extensions/EndpointSecurity/Made.swift": "Extensions", "Extensions/Made.swift": "Extensions",
            "Extensions/NetworkFilter/Made.swift": "Extensions/NetworkFilter", "Helper/Deep/Made.swift": "Helper",
            "Extensions/NetworkFilterMore/Made.swift": "Extensions",
        ]
        for (path, folder) in folders where ImportRules.folderRule(for: path)?.path != folder {
            problems.append(Violation(location: path, message: "is not read under the rule for \(folder)"))
        }
        if problems.isEmpty, !marked.isEmpty {
            print("Refused all \(marked.count) deliberate lines in \(fixture), read as each folder of root code.")
        }
        return problems
    }

    /// Files of a made-up tree that the rule must let through, and those it must refuse. Each holds one import that
    /// is right, so only its name or its place can be what is wrong.
    static let rightFiles = [
        "Extensions/.DS_Store", "Extensions/NetworkFilter/Deep/Made.swift", "Extensions/NetworkFilter/Info.plist",
        "Extensions/README.md", "Helper/Made.entitlements", "Helper/Made.swift",
    ]
    static let wrongFiles = [
        "Extensions/.hidden.c", "Extensions/Makefile", "Extensions/Kernel.metal", "Extensions/NetworkFilter/Driver.iig",
        "Extensions/NetworkFilter/Library.dylib", "Extensions/NetworkFilter/module.modulemap", "Helper/Assembly.s",
        "Helper/Code.c", "Helper/Code.cp", "Helper/Code.h", "Helper/Code.mm", "Helper/Letters.SWIFT",
        "Helper/Template.gyb",
    ]
    /// A folder that is a bundle or built code, with a file inside that is refused by its own name too.
    static let wrongFolder = "Helper/Built.framework"
    /// Links in the made-up tree, each with what it leads to: a folder and a file elsewhere, and a file beside it.
    static let links = [
        "Extensions/Linked": "Elsewhere", "Helper/Far.swift": "Elsewhere/Far.swift", "Helper/Near.swift":
            "Helper/Made.swift",
    ]

    /// The rule on real files, folders and links: made in a temporary folder, looked at, and removed.
    static func treeSelfTest() -> [Violation] {
        let location = "Scripts/check-imports.swift"
        let manager = FileManager.default
        let tree = manager.temporaryDirectory.appending(path: "sight-root-code-\(UUID().uuidString)")
        defer { try? manager.removeItem(at: tree) }
        let whole = tree.appending(path: "whole")
        let linked = tree.appending(path: "linked")
        do {
            for file in rightFiles + wrongFiles + ["\(wrongFolder)/Built", "Elsewhere/Far.swift"] {
                let made = whole.appending(path: file)
                try manager.createDirectory(at: made.deletingLastPathComponent(), withIntermediateDirectories: true)
                try Data("import SightCore\n".utf8).write(to: made)
            }
            for (link, target) in links {
                try manager.createSymbolicLink(
                    at: whole.appending(path: link), withDestinationURL: whole.appending(path: target)
                )
            }
            // A tree whose whole folder of root code is a link.
            try manager.createDirectory(at: linked, withIntermediateDirectories: true)
            try manager.createSymbolicLink(
                at: linked.appending(path: "Helper"), withDestinationURL: whole.appending(path: "Elsewhere")
            )
        } catch {
            return [Violation(location: location, message: "could not make the made-up tree of root code")]
        }
        let expected = (wrongFiles + links.keys + [wrongFolder, "\(wrongFolder)/Built"]).sorted()
        let found = look(in: whole).map(\.location).sorted()
        var problems = Set(expected).symmetricDifference(found).sorted().map { path in
            "the root rule \(found.contains(path) ? "refused" : "let through") \(path) in the made-up tree"
        }
        if problems.isEmpty, found != expected {
            problems.append("the root rule refused something in the made-up tree more than once")
        }
        if !look(in: linked).contains(where: { $0.location == "Helper" }) {
            problems.append("the root rule let through a folder of root code that is a link")
        }
        if problems.isEmpty {
            print("Refused all \(expected.count + 1) deliberate files, folders and links of root code.")
        }
        return problems.map { Violation(location: location, message: $0) }
    }
}

/// The app's project file, as XcodeGen reads it with its templates and included files worked in. Third-party code comes
/// into the project through two packages under Packages/ (`ImportRules.modulesWithOutsideCode`), which the app alone
/// links, but that its tests link the store. So
/// - every package it names is a folder under Packages/, where the rules above read its manifest;
/// - every target links such packages, targets of this project and frameworks of the system, and nothing else. What it
///   links of a package, and that only the app links one of those two, is `LinkedProductCheck`'s: this reading does not
///   say it;
/// - every target compiles the files of folders that have an import rule (`ImportRules.folderRules`): the app those of
///   App, its tests those and Tests/App's, any other target those of another folder. So another target of tests is
///   refused until its folder has a rule;
/// - nothing in it has XcodeGen write a file beside the project or run a command, since this script has the project
///   generated too (`LinkedProductCheck`), and may change nothing here.
/// A framework of the system is one that the macOS SDK holds by that name. Xcode takes any name, and looks for it among
/// what the build has made as well, where the app's own Sparkle.framework lies.
/// First the rule runs on made-up projects, each with one deliberate mistake, and fails unless it refuses each of them
/// and lets the right one through. What it does not see: a library named in a build setting, and what a build script
/// does.
enum ProjectCheck {
    static let file = "project.yml"
    static let app = "Sight"
    /// The tests of the app's own code, which compile the app's files and so link the store as well (Tests/App).
    static let testsOfTheApp = "SightAppTests"

    static func run(root: URL) -> [Violation] {
        guard let project = dumpProject(root.appending(path: file)) else {
            return [Violation(location: file, message: "could not read the project file with xcodegen")]
        }
        let system = systemLibraries()
        guard system.contains("Security.framework"), system.contains("libz.tbd") else {
            return [Violation(location: file, message: "could not read which frameworks the macOS SDK holds")]
        }
        return selfTest() + check(project, system: system).map { Violation(location: file, message: $0) }
    }

    static func dumpProject(_ file: URL) -> [String: Any]? {
        output(of: ["xcodegen", "dump", "--type", "parsed-json", "--no-env", "--spec", file.path]).flatMap {
            try? JSONSerialization.jsonObject(with: $0) as? [String: Any]
        }
    }

    /// The frameworks and libraries of the macOS SDK, by the names a project gives them.
    static func systemLibraries() -> Set<String> {
        guard let path = output(of: ["xcrun", "--sdk", "macosx", "--show-sdk-path"]),
              let sdk = String(data: path, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
        else { return [] }
        return ["System/Library/Frameworks", "usr/lib"].reduce(into: []) { names, folder in
            names.formUnion((try? FileManager.default.contentsOfDirectory(atPath: "\(sdk)/\(folder)")) ?? [])
        }
    }

    /// What XcodeGen would write into the repository or run when it generates the project.
    static func writers(in project: [String: Any]) -> [String] {
        let options = project["options"] as? [String: Any] ?? [:]
        let targets = project["targets"] as? [String: [String: Any]] ?? [:]
        return ["postGenCommand", "preGenCommand"].filter { options[$0] is String }
            + targets.sorted { $0.key < $1.key }.flatMap { name, target in
                ["entitlements", "info"].filter { target[$0] is [String: Any] }.map { "\($0) of the target \(name)" }
            }
    }

    static func check(_ project: [String: Any], system: Set<String>) -> [String] {
        let packages = project["packages"] as? [String: [String: Any]] ?? [:]
        let targets = project["targets"] as? [String: [String: Any]] ?? [:]
        var messages = writers(in: project).map { writer in
            "it has \(writer): XcodeGen would write a file or run a command wherever the project is generated, this "
                + "script among them. Write the file by hand, and name it in a setting (INFOPLIST_FILE, "
                + "CODE_SIGN_ENTITLEMENTS)"
        }
        if packages.isEmpty || targets[app]?["type"] as? String != "application" {
            messages.append("it has no packages, or no application named \(app), as this check reads it")
        }
        if let others = project["projectReferences"] as? [String: Any], !others.isEmpty {
            messages.append("names another project: \(others.keys.sorted().joined(separator: ", "))")
        }
        for (name, package) in packages.sorted(by: { $0.key < $1.key })
            where package["path"] as? String != "Packages/\(name)" || package["github"] != nil || package["url"] != nil
        {
            messages.append("the package \(name) is not the folder Packages/\(name): a package from elsewhere needs a "
                + "rule in this script, and a package under Packages/ that holds it")
        }
        for (name, target) in targets.sorted(by: { $0.key < $1.key }) {
            messages += check(
                target, named: name, packages: Set(packages.keys), targets: Set(targets.keys), system: system
            )
        }
        return messages
    }

    static func check(
        _ target: [String: Any], named name: String, packages: Set<String>, targets: Set<String>, system: Set<String>
    ) -> [String] {
        guard let dependencies = target["dependencies"] as? [[String: Any]],
              let sources = target["sources"] as? [[String: Any]]
        else {
            return ["the target \(name) has no list of dependencies or sources, as this check reads it"]
        }
        // A bundle of tests and nothing else, so that nothing that ships can come in under their name.
        let isOfTheTests = name == testsOfTheApp && target["type"] as? String == "bundle.unit-test"
        var messages: [String] = []
        for dependency in dependencies {
            if let package = dependency["package"] as? String, packages.contains(package) {
                continue
            }
            let other = dependency["target"] as? String
            let library = dependency["root"] is String ? nil : dependency["sdk"] as? String
            if !targets.contains(other ?? ""), !system.contains(library ?? "") {
                let what = dependency.filter { $0.value is String }.map { "\($0.key) \($0.value)" }.sorted()
                messages.append("the target \(name) links something that is no package under Packages/, no target here "
                    + "and no framework of the system: \(what.joined(separator: ", "))")
            }
        }
        for source in sources where !["resources", "none"].contains(source["buildPhase"] as? String) {
            let path = source["path"] as? String ?? ""
            if !mayCompile(path, isApp: name == app, isOfTheTests: isOfTheTests) {
                messages.append("the target \(name) compiles \(path), which has no import rule for it: the app "
                    + "compiles App, its tests that and Tests/App, and any other target a folder with a rule of its "
                    + "own. A new folder, that of another test target too, gets its rule in `ImportRules.folderRules` "
                    + "in Scripts/check-imports.swift")
            }
        }
        return messages
    }

    /// Whether the folder has an import rule that is meant for this target.
    private static func mayCompile(_ path: String, isApp: Bool, isOfTheTests: Bool) -> Bool {
        let rule = path.split(separator: "/").contains("..") ? nil : ImportRules.folderRule(for: path)
        return switch rule?.path {
        case nil: false
        case AppImportCheck.folder: isApp || isOfTheTests
        case AppImportCheck.tests: isOfTheTests
        default: !isApp && !isOfTheTests
        }
    }

    /// A made-up project in the shape XcodeGen gives, with nothing wrong: the app, its tests, and a helper.
    static func madeUp() -> [String: Any] {
        let phase: [String: Any] = ["path": "Resources/made-up.json", "buildPhase": "resources"]
        let linked: [[String: Any]] = ["SightCore", "SightStore", "SightUpdates"].map {
            ["package": $0, "embed": NSNull()]
        }
        return [
            "projectReferences": [String: Any](),
            "packages": Dictionary(uniqueKeysWithValues: ["SightCore", "SightStore", "SightUpdates"].map { name in
                (name, ["path": "Packages/\(name)", "excludeFromProject": false] as [String: Any])
            }),
            "targets": [
                app: [
                    "type": "application", "sources": [["path": "App"], phase],
                    "dependencies": linked + [["target": "MadeHelper"]],
                ],
                testsOfTheApp: [
                    "type": "bundle.unit-test", "sources": [["path": "App"], ["path": "Tests/App"]],
                    "dependencies": [["package": "SightCore"], ["package": "SightStore"]],
                ],
                "MadeHelper": [
                    "type": "tool", "sources": [["path": "Helper"]],
                    "dependencies": [["package": "SightCore"], ["sdk": "Security.framework", "root": NSNull()]],
                ],
            ],
        ]
    }

    /// The deliberate mistakes: what each is, and how it changes the made-up project.
    static func mistakes() -> [(what: String, project: [String: Any])] {
        func package(_ name: String, _ value: [String: Any]) -> [String: Any] {
            var project = madeUp()
            var packages = project["packages"] as? [String: Any] ?? [:]
            packages[name] = value
            project["packages"] = packages
            return project
        }
        func written(_ key: String) -> [String: Any] {
            var project = madeUp()
            var targets = project["targets"] as? [String: [String: Any]] ?? [:]
            targets["MadeHelper"]?[key] = ["path": "Helper/Written.plist", "properties": [String: Any]()]
            project["targets"] = targets
            return project
        }
        func project(_ key: String, _ value: [String: Any]) -> [String: Any] {
            madeUp().merging([key: value]) { _, new in new }
        }
        return [
            ("another project", project("projectReferences", ["Other": ["path": "Vendor/Other.xcodeproj"]])),
            ("a command before it is generated", project("options", ["preGenCommand": "made-up"])),
            ("a command after it", project("options", ["postGenCommand": "made-up", "preGenCommand": NSNull()])),
            ("an Info.plist that XcodeGen writes", written("info")),
            ("entitlements that XcodeGen writes", written("entitlements")),
            ("a helper that links the app's framework by name", target(
                "MadeHelper", "dependencies", ["sdk": "Sparkle.framework", "root": NSNull()]
            )),
            ("a package from an address", package("Other", ["github": "made-up/other.git", "majorVersion": "7.0.0"])),
            ("a package of ours from an address", package("SightCore", ["url": "https://example.com/SightCore.git"])),
            ("a package from another folder", package("Other", ["path": "Vendor/Other"])),
            ("a package under another's name", package("SightCore", ["path": "Packages/SightStore"])),
            ("a helper that links a package not named", target("MadeHelper", "dependencies", ["package": "Other"])),
            ("a target of another project", target("MadeHelper", "dependencies", ["target": "Other/Made"])),
            ("a framework from the disk", target(app, "dependencies", ["framework": "Vendor/Other.framework"])),
            ("a Carthage framework", target(app, "dependencies", ["carthage": "Other", "linkType": "dynamic"])),
            ("a system framework by a path", target(app, "dependencies", ["sdk": "../Other.framework"])),
            ("a helper compiled from a folder with no rule", target("MadeHelper", "sources", ["path": "Vendor/Root"])),
            ("a helper compiled from the app's folder", target("MadeHelper", "sources", ["path": "App/Made.swift"])),
            ("a helper compiled from outside", target("MadeHelper", "sources", ["path": "Helper/../Vendor"])),
            ("an app compiled from another folder", target(app, "sources", ["path": "Vendor/Other"])),
            ("an app compiled with its tests", target(app, "sources", ["path": "Tests/App"])),
            ("a helper compiled from the app's tests", target("MadeHelper", "sources", ["path": "Tests/App"])),
            ("the app's tests, with a helper's files", target(testsOfTheApp, "sources", ["path": "Helper"])),
            ("a tool under the name of the app's tests, compiled from the app's folder", toolNamedAsTheTests()),
        ]
    }

    /// The made-up project with one more value in a list of a target's.
    private static func target(_ name: String, _ key: String, _ value: [String: Any]) -> [String: Any] {
        var project = madeUp()
        var targets = project["targets"] as? [String: [String: Any]] ?? [:]
        let values = targets[name]?[key] as? [[String: Any]] ?? []
        targets[name]?[key] = values + [value]
        project["targets"] = targets
        return project
    }

    private static func toolNamedAsTheTests() -> [String: Any] {
        var project = madeUp()
        var targets = project["targets"] as? [String: [String: Any]] ?? [:]
        targets[testsOfTheApp] = ["type": "tool", "sources": [["path": "App"]], "dependencies": [[String: Any]]()]
        project["targets"] = targets
        return project
    }

    static func selfTest() -> [Violation] {
        let location = "Scripts/check-imports.swift"
        let mistakes = mistakes()
        let system: Set = ["Security.framework"]
        var problems = check(madeUp(), system: system).map {
            "the project rule refused a made-up project with nothing wrong: \($0)"
        }
        for mistake in mistakes {
            let found = check(mistake.project, system: system).count
            if found != 1 {
                problems.append("the project rule refused \(mistake.what) \(found) time(s), not once")
            }
        }
        if problems.isEmpty {
            print("Refused all \(mistakes.count) deliberate projects.")
        }
        return problems.map { Violation(location: location, message: $0) }
    }
}

/// The products of packages that each target of the app's project links. A dependency can name a package and, beside
/// it, a product of another one (`package: SightCore` with `product: SightUpdates`), and the project that XcodeGen
/// generates then holds the product's name alone, so Xcode links that product wherever it is. `ProjectCheck` cannot see
/// it: `xcodegen dump` leaves the product out where it works templates in, and the templates where it keeps the
/// product. So this rule has the project generated in a temporary folder and reads there what Xcode will read:
/// - every product a target links, or only depends on, is declared by exactly one package under Packages/;
/// - only the app links one of a package that holds third-party code (`ImportRules.modulesWithOutsideCode`), but for
///   its tests, which compile its files and so link SightStore. They are a bundle of unit tests and nothing else, so
///   that nothing that ships can come in under their name;
/// - no target depends on those tests or holds their bundle, or that code would come along in what ships, a helper that
///   runs as root among it.
/// First the rule runs on a project of deliberate mistakes, which goes through XcodeGen the same way, and fails unless
/// it refuses each of them and nothing else.
enum LinkedProductCheck {
    /// The products a target links or depends on, whether it is a bundle of unit tests, and whether it depends on the
    /// app's tests or holds their bundle.
    struct Target {
        var products: Set<String> = []
        var isUnitTests = false
        var takesTheTests = false
    }

    static func run(root: URL, packages: [String: PackageManifest]) -> [Violation] {
        let selfTest = selfTest()
        guard let linked = linkedProducts(of: root.appending(path: ProjectCheck.file)),
              linked[ProjectCheck.app]?.products.isEmpty == false
        else {
            return selfTest + [Violation(
                location: ProjectCheck.file,
                message: "could not read what \(ProjectCheck.app) links in the project xcodegen generates"
            )]
        }
        var owners: [String: [String]] = [:]
        for (package, manifest) in packages {
            for product in manifest.products.keys {
                owners[product, default: []].append(package)
            }
        }
        return selfTest + check(linked, owners: owners).map {
            Violation(location: ProjectCheck.file, message: $0.message)
        }
    }

    static func check(
        _ linked: [String: Target], owners: [String: [String]]
    ) -> [(target: String, message: String)] {
        linked.sorted { $0.key < $1.key }.flatMap { name, target in
            let isOfTheTests = name == ProjectCheck.testsOfTheApp && target.isUnitTests
            let tests = "the target \(name) depends on \(ProjectCheck.testsOfTheApp) or holds its bundle, and through "
                + "it third-party code and the app's files: no target may"
            return (target.takesTheTests ? [(name, tests)] : []) + target.products.sorted().compactMap { product in
                let packages = (owners[product] ?? []).sorted()
                let start = "the target \(name) links the product \(product)"
                guard let package = packages.first, packages.count == 1 else {
                    let found = packages.isEmpty ? "none does" : packages.joined(separator: " and ") + " do"
                    return (name, "\(start), which exactly one package under Packages/ has to declare: \(found)")
                }
                let mayLinkIt = name == ProjectCheck.app || (isOfTheTests && package == "SightStore")
                guard mayLinkIt || !ImportRules.modulesWithOutsideCode.contains(package) else {
                    return (name, "\(start) of \(package), and through it third-party code: only the app may")
                }
                return nil
            }
        }
    }

    /// The products each target links or depends on, by the target's name, or `nil` when the project cannot be read, or
    /// would write or run something when it is generated (`ProjectCheck` says what).
    static func linkedProducts(of spec: URL) -> [String: Target]? {
        let manager = FileManager.default
        let folder = manager.temporaryDirectory.appending(path: "sight-project-\(UUID().uuidString)")
        defer { try? manager.removeItem(at: folder) }
        guard let dumped = ProjectCheck.dumpProject(spec), ProjectCheck.writers(in: dumped).isEmpty,
              (try? manager.createDirectory(at: folder, withIntermediateDirectories: true)) != nil,
              output(of: [
                  "xcodegen", "generate", "--quiet", "--no-env", "--spec", spec.path, "--project", folder.path,
              ]) != nil
        else { return nil }
        let made = (try? manager.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        guard let project = made.first, made.count == 1,
              let data = try? Data(contentsOf: project.appending(path: "project.pbxproj")),
              let list = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let objects = list["objects"] as? [String: [String: Any]]
        else { return nil }
        return linkedProducts(in: objects)
    }

    /// A target names a product in its own list, in a dependency, or in a file of a build phase. A name that cannot be
    /// read is kept as a question mark, which no package declares.
    static func linkedProducts(in objects: [String: [String: Any]]) -> [String: Target] {
        func identifiers(_ object: [String: Any]?, _ key: String) -> [String] {
            object?[key] as? [String] ?? []
        }
        func value(_ key: String, of identifier: String?) -> String? {
            identifier.flatMap { objects[$0]?[key] as? String }
        }
        let targets = objects.filter { ($0.value["isa"] as? String)?.hasSuffix("Target") ?? false }
        let tests = targets.filter { $0.value["name"] as? String == ProjectCheck.testsOfTheApp }
        let bundles = Set(tests.values.compactMap { value("path", of: $0["productReference"] as? String) })
        var linked: [String: Target] = [:]
        for object in targets.values {
            let files = identifiers(object, "buildPhases").flatMap { identifiers(objects[$0], "files") }
            let products = identifiers(object, "packageProductDependencies")
                + (files + identifiers(object, "dependencies")).compactMap { objects[$0]?["productRef"] as? String }
            let name = object["name"] as? String ?? "?"
            linked[name, default: Target()].products
                .formUnion(products.map { objects[$0]?["productName"] as? String ?? "?" })
            linked[name]?.isUnitTests = object["productType"] as? String == "com.apple.product-type.bundle.unit-test"
            // A file is known by its name, whether the target put it there or the project names it a second time.
            let held = files.compactMap { value("path", of: value("fileRef", of: $0)) }
                .map { URL(filePath: $0).lastPathComponent }
            let depends = identifiers(object, "dependencies").compactMap { value("target", of: $0) }
            if !bundles.isDisjoint(with: held) || depends.contains(where: { tests[$0] != nil }) {
                linked[name]?.takesTheTests = true
            }
        }
        return linked
    }

    /// The project of deliberate mistakes. Each target but `Sight` and `Right` makes one, and is named for it.
    static let mistakes = """
    name: Mistakes
    packages:
      SightCore: {path: Packages/SightCore}
      SightStore: {path: Packages/SightStore}
      SightUpdates: {path: Packages/SightUpdates}
    targetTemplates:
      Tool: {type: tool, platform: macOS, sources: [Code]}
      Hidden:
        dependencies: [{package: SightCore, product: SightUpdates}]
    targets:
      Sight:
        type: application
        platform: macOS
        sources: [Code]
        dependencies: [{package: SightCore}, {package: SightStore}, {package: SightUpdates}]
      Right:
        templates: [Tool]
        dependencies: [{package: SightCore}, {package: SightCore, product: SightPolicy}, {sdk: Security.framework}]
      UpdatesByPackage:
        templates: [Tool]
        dependencies: [{package: SightUpdates}]
      StoreByPackage:
        templates: [Tool]
        dependencies: [{package: SightStore}]
      UpdatesByProduct:
        templates: [Tool]
        dependencies: [{package: SightCore, product: SightUpdates}]
      StoreInAList:
        templates: [Tool]
        dependencies: [{package: SightCore, products: [SightCore, SightStore]}]
      UpdatesNotLinked:
        templates: [Tool]
        dependencies: [{package: SightCore, product: SightUpdates, link: false}]
      UpdatesFromATemplate:
        templates: [Tool, Hidden]
      Undeclared:
        templates: [Tool]
        dependencies: [{package: SightCore, product: GRDB}]
      DeclaredTwice:
        templates: [Tool]
        dependencies: [{package: SightCore, product: MadeTwice}]
      Plugin:
        templates: [Tool]
        buildToolPlugins: [{package: SightCore, plugin: MadePlugin}]
      SightAppTests:
        type: bundle.unit-test
        platform: macOS
        sources: [Code]
        dependencies: [{package: SightCore}, {package: SightStore}, {package: SightUpdates}]
      TestsInside:
        templates: [Tool]
        dependencies: [{package: SightCore}, {target: SightAppTests, embed: true}]
      TestsBuiltFirst:
        templates: [Tool]
        dependencies: [{target: SightAppTests, embed: false, link: false}]
      TestsByTheirFile:
        templates: [Tool]
        dependencies: [{bundle: SightAppTests.xctest}]
    """

    static func selfTest() -> [Violation] {
        let location = "Scripts/check-imports.swift"
        let manager = FileManager.default
        let folder = manager.temporaryDirectory.appending(path: "sight-mistakes-\(UUID().uuidString)")
        defer { try? manager.removeItem(at: folder) }
        let spec = folder.appending(path: "project.yml")
        do {
            for name in ["Code", "Packages/SightCore", "Packages/SightStore", "Packages/SightUpdates"] {
                try manager.createDirectory(at: folder.appending(path: name), withIntermediateDirectories: true)
            }
            try Data("let made = 1\n".utf8).write(to: folder.appending(path: "Code/Made.swift"))
            try Data(mistakes.utf8).write(to: spec)
        } catch {
            return [Violation(location: location, message: "could not make the project of deliberate mistakes")]
        }
        guard let linked = linkedProducts(of: spec) else {
            return [Violation(location: location, message: "could not read the project of deliberate mistakes")]
        }
        let owners = [
            "SightCore": ["SightCore"], "SightPolicy": ["SightPolicy"], "SightStore": ["SightStore"],
            "SightUpdates": ["SightUpdates"], "MadeTwice": ["SightCore", "SightNet"],
        ]
        let refused = check(linked, owners: owners).map(\.target)
        let wrong = Set(linked.keys).subtracting([ProjectCheck.app, "Right"])
        var problems = wrong.symmetricDifference(refused).sorted().map { target in
            "the product rule \(refused.contains(target) ? "refused" : "let through") the made-up target \(target)"
        }
        // Thirteen targets with a mistake each, and the app and the helper with none: the count shows that all were
        // read. The app's tests are refused once, for the update library, and not for the store.
        if linked.count != 15 || refused.count != 13 {
            problems.append("the product rule read \(linked.count) made-up targets, and refused \(refused.count) times")
        }
        if let tool = linked["StoreByPackage"], check([ProjectCheck.testsOfTheApp: tool], owners: owners).count != 1 {
            problems.append("the product rule let a tool link the store under the name of the app's tests")
        }
        if check([ProjectCheck.app: Target(products: ["GRDB"])], owners: owners).count != 1 {
            problems.append("the product rule let the app link a product that no package of ours declares")
        }
        if check([ProjectCheck.app: Target(products: ["SightStore"], takesTheTests: true)], owners: owners).count != 1 {
            problems.append("the product rule let the app take its tests along")
        }
        if problems.isEmpty {
            print("Refused all \(refused.count) deliberate targets of a generated project.")
        }
        return problems.map { Violation(location: location, message: $0) }
    }
}

/// Every module a target imports is one its manifest declares. `Scripts/check-packages` builds several packages, one
/// after another, into each shared build folder, and every module built there can be found by every later compile in
/// that folder. So a package could import a module its `Package.swift` never names, and still build, only because an
/// earlier package in the same folder built it; on its own it would fail. The compiler cannot catch that there, so this
/// rule does: in every package under Packages/, in the tools' (Scripts/probe and Scripts/traffic-lab) and in every
/// package under Scripts/spikes/ (found by its Package.swift), every target (sources, tests and executables) may import
/// only
/// - its own module;
/// - a module of a target or product it declares as a dependency in its manifest: declared directly, as a dependency's
///   own dependencies do not count (a target that imports a module says so in its manifest);
/// - a system or toolchain module that `systemModules` lists.
/// An import is read with its attributes and kind (`@testable`, `@preconcurrency`, `import struct M.T`), in the code
/// with its comments and strings taken out, in the files the target compiles (its `sources` and `exclude`). The rule
/// fails if it would not read a package outside Packages/ that Scripts/check builds (`builtOutsidePackages`).
/// First the rule runs on a fixture package that is never built (`fixtureFolder`) and fails unless it refuses exactly
/// the lines marked there.
enum DependencyCheck {
    /// Modules of the SDK and the toolchain, which no package here builds. A module not listed here and not declared
    /// is refused, so the first import of another system module adds it here.
    static let systemModules: Set<String> = [
        "Accessibility", "AppKit", "Charts", "Cocoa", "Combine", "CoreAudio", "CoreFoundation", "CoreGraphics",
        "CoreServices", "CoreText", "CryptoKit", "Darwin", "DiskArbitration", "Dispatch", "EndpointSecurity",
        "Foundation", "IOKit",
        "ImageIO", "Metal", "Network", "NetworkExtension", "OSLog", "Observation", "SQLite3", "Security",
        "ServiceManagement", "Swift", "SwiftUI", "Synchronization", "SystemConfiguration", "SystemExtensions",
        "Testing",
        "UIKit",
        "UniformTypeIdentifiers", "WebKit", "XCTest", "notify", "os",
    ]
    /// The packages the shared build folders hold besides those under Packages/: Scripts/check builds these there, and
    /// the packages of spikes S1 and S6 each in a folder of its own.
    static let builtOutsidePackages = tools + ["Scripts/spikes/s3-capture"]

    /// The developer tools that are packages of their own: the probe and the traffic lab.
    static let tools = ["Scripts/probe", "Scripts/traffic-lab"]

    /// The tools' packages and every package under Scripts/spikes/, found by their Package.swift.
    static func otherPackageFolders(root: URL) -> [String] {
        let spikes = (try? FileManager.default.contentsOfDirectory(atPath: root.appending(path: "Scripts/spikes").path))
            ?? []
        return (tools + spikes.map { "Scripts/spikes/\($0)" }).filter { folder in
            FileManager.default.fileExists(atPath: root.appending(path: "\(folder)/Package.swift").path)
        }.sorted()
    }

    /// The rule on the tools' packages and the spikes' packages. It fails if it would not read a package that
    /// the shared build folders hold.
    static func checkOtherPackages(root: URL, packages: [String: PackageManifest]) -> [Violation] {
        let folders = otherPackageFolders(root: root)
        var violations = Set(builtOutsidePackages).subtracting(folders).sorted().map { folder in
            Violation(
                location: "Scripts/check-imports.swift",
                message: "the manifest dependency rule does not read \(folder), which Scripts/check builds"
            )
        }
        for folder in folders {
            let packageURL = root.appending(path: folder)
            guard let manifest = ImportCheck.dumpPackage(at: packageURL), !manifest.targets.isEmpty else {
                violations.append(Violation(
                    location: "\(folder)/Package.swift",
                    message: "could not read the package manifest, or it has no target"
                ))
                continue
            }
            violations += BinaryArchiveCheck.check(manifest, packageName: folder, location: "\(folder)/Package.swift")
            violations += check(manifest, packageURL: packageURL, root: root, packages: packages)
        }
        return violations
    }

    /// Whether the target compiles the file: inside what its `sources` name, if it names any, and outside what its
    /// `exclude` names.
    static func compiles(_ file: URL, in folder: URL, target: ManifestTarget) -> Bool {
        let base = folder.standardizedFileURL.path + "/"
        let path = file.standardizedFileURL.path
        guard path.hasPrefix(base) else { return false }
        let relative = String(path.dropFirst(base.count))
        func within(_ entry: String) -> Bool {
            let entry = entry.hasSuffix("/") ? String(entry.dropLast()) : entry
            return relative == entry || relative.hasPrefix(entry + "/")
        }
        if let sources = target.sources, !sources.contains(where: within) {
            return false
        }
        return !target.exclude.contains(where: within)
    }

    /// The fixture package: deliberate mistakes, never built (no target or package includes Scripts/fixtures).
    static let fixtureFolder = "Scripts/fixtures/dependency-imports"
    /// Imports the fixture must show refused, and imports it must show passing, by file.
    static let fixtureRefused = [
        "Sources/FixtureKit/FixtureKit.swift": ["SightNet", "SightVitals", "SightPolicy", "GRDB", "ProbeKit"],
        "Tests/FixtureKitTests/FixtureKitTests.swift": ["SightCore", "SightNet"],
    ]
    static let fixturePassing = [
        "Sources/FixtureKit/FixtureKit.swift": ["Foundation", "SightCore", "Synchronization"],
        "Tests/FixtureKitTests/FixtureKitTests.swift": ["FixtureKit", "Testing"],
    ]

    /// The fixture's manifest, in the shape `swift package dump-package` gives: the library target depends on
    /// SightCore's product, and the test target on the library only.
    static func fixtureManifest() -> [String: Any] {
        [
            "name": "FixtureKit",
            "dependencies": [["fileSystem": [["identity": "sightcore", "path": "../../../Packages/SightCore"]]]],
            "products": [["name": "FixtureKit", "targets": ["FixtureKit"]]],
            "targets": [
                [
                    "name": "FixtureKit",
                    "type": "regular",
                    "dependencies": [["product": ["SightCore", "SightCore", NSNull(), NSNull()]]],
                ],
                ["name": "FixtureKitTests", "type": "test", "dependencies": [["byName": ["FixtureKit", NSNull()]]]],
            ],
        ]
    }

    /// An import the rule refuses: where it is, in which target, and of which module.
    struct Refusal {
        let path: String
        let line: Int
        let target: String
        let module: String
    }

    /// The violations in every target of one package.
    static func check(
        _ manifest: PackageManifest,
        packageURL: URL,
        root: URL,
        packages: [String: PackageManifest]
    ) -> [Violation] {
        let (refusals, unread) = refusals(in: manifest, packageURL: packageURL, root: root, packages: packages)
        let packageModules = Set(packages.values.flatMap { $0.targets.map(\.name) }).union(ImportRules.outsideModules)
        return unread + refusals.map { refusal in
            let known = packageModules.contains(refusal.module) || refusal.module.hasPrefix("Sight")
            let what = known ? "" : ", nor a system module that DependencyCheck.systemModules lists"
            return Violation(
                location: "\(refusal.path):\(refusal.line)",
                message: "package \(manifest.name), target \(refusal.target) imports \(refusal.module), which is not "
                    + "a dependency the target declares in its Package.swift\(what): a build folder shared with "
                    + "other packages would hide it"
            )
        }
    }

    /// Every refused import in every target of one package, and the files that could not be read.
    static func refusals(
        in manifest: PackageManifest,
        packageURL: URL,
        root: URL,
        packages: [String: PackageManifest]
    ) -> (refusals: [Refusal], unread: [Violation]) {
        var refusals: [Refusal] = []
        var unread: [Violation] = []
        for target in manifest.targets {
            let allowed = allowedModules(of: target, in: manifest, packages: packages)
            let folder = packageURL.appending(path: target.path ?? "\(target.type == "test" ? "Tests" : "Sources")/"
                + target.name)
            for file in ImportCheck.swiftFiles(in: folder) where compiles(file, in: folder, target: target) {
                let path = ImportCheck.relativePath(of: file, root: root)
                guard let text = try? String(contentsOf: file, encoding: .utf8) else {
                    unread.append(Violation(location: path, message: "could not read the file"))
                    continue
                }
                let code = SourceCleaner.clean(text, keepingStrings: false)
                refusals += SamplingCheck.refusedImports(in: code, allowed: allowed).map { refused in
                    Refusal(path: path, line: refused.number, target: target.name, module: refused.module)
                }
            }
        }
        return (refusals, unread)
    }

    /// The target's own module, the modules of what it declares as dependencies, and the system modules.
    static func allowedModules(
        of target: ManifestTarget,
        in manifest: PackageManifest,
        packages: [String: PackageManifest]
    ) -> Set<String> {
        var allowed = systemModules.union([target.name])
        for dependency in target.declared {
            switch dependency.kind {
            case .target:
                allowed.insert(dependency.name)
            case .byName where manifest.targets.contains(where: { $0.name == dependency.name }):
                allowed.insert(dependency.name)
            case .byName:
                // A bare name that is no target of this package names a product of the package of the same name.
                allowed.formUnion(productModules(dependency.name, package: dependency.name, packages: packages))
            case .product:
                let package = dependency.package ?? dependency.name
                allowed.formUnion(productModules(dependency.name, package: package, packages: packages))
            }
        }
        return allowed
    }

    /// The modules a product is made of: its targets, read from its package's manifest when the package is under
    /// Packages/, else the modules `ImportRules.outsidePackages` lists for that package, else the product's name.
    static func productModules(_ product: String, package: String, packages: [String: PackageManifest]) -> Set<String> {
        let key = package.lowercased()
        if let manifest = packages.values.first(where: { $0.name.lowercased() == key }) {
            return Set(manifest.products[product] ?? [product])
        }
        let outside = ImportRules.outsidePackages.values.joined().first { $0.identity == key }
        return outside?.modules ?? [product]
    }

    /// Checks that the rule refuses exactly the marked lines of the fixture package, among them the imports
    /// `fixtureRefused` names, and lets through the imports `fixturePassing` names.
    static func selfTest(root: URL, packages: [String: PackageManifest]) -> [Violation] {
        guard let manifest = ImportCheck.manifest(from: fixtureManifest()), packages["SightCore"] != nil else {
            return [Violation(
                location: fixtureFolder,
                message: "could not read the fixture's manifest, or SightCore's"
            )]
        }
        let packageURL = root.appending(path: fixtureFolder)
        let (found, unread) = refusals(in: manifest, packageURL: packageURL, root: root, packages: packages)
        var problems = unread
        var marked = 0
        for file in Set(fixtureRefused.keys).union(fixturePassing.keys).sorted() {
            let path = "\(fixtureFolder)/\(file)"
            guard let text = try? String(contentsOf: root.appending(path: path), encoding: .utf8) else {
                problems.append(Violation(location: path, message: "could not read the fixture"))
                continue
            }
            let markedLines = Set(text.components(separatedBy: "\n").enumerated().compactMap { offset, line in
                line.contains(SamplingCheck.mark) ? offset + 1 : nil
            })
            marked += markedLines.count
            let inFile = found.filter { $0.path == path }
            let refusedLines = Set(inFile.map(\.line))
            problems += markedLines.subtracting(refusedLines).sorted().map {
                Violation(location: "\(path):\($0)", message: "the manifest dependency rule missed this refused line")
            }
            problems += refusedLines.subtracting(markedLines).sorted().map {
                Violation(
                    location: "\(path):\($0)",
                    message: "the manifest dependency rule refused a line with no mark"
                )
            }
            problems += moduleProblems(file: file, path: path, text: text, refused: inFile)
        }
        if problems.isEmpty, marked > 0 {
            print("Refused all \(marked) deliberate lines in \(fixtureFolder).")
        } else if marked == 0 {
            problems.append(Violation(location: fixtureFolder, message: "the fixture marks no refused line"))
        }
        return problems
    }

    /// The fixture file's imports `fixtureRefused` names that the rule did not refuse, and those `fixturePassing`
    /// names that the file does not hold or that the rule refused.
    static func moduleProblems(file: String, path: String, text: String, refused: [Refusal]) -> [Violation] {
        let refusedModules = Set(refused.map(\.module))
        let code = SourceCleaner.clean(text, keepingStrings: false)
        let imported = Set(SamplingCheck.refusedImports(in: code, allowed: []).map(\.module))
        var problems: [Violation] = []
        for module in fixtureRefused[file] ?? [] where !refusedModules.contains(module) {
            problems.append(Violation(location: path, message: "the fixture has no refused import of \(module)"))
        }
        for module in fixturePassing[file] ?? [] where !imported.contains(module) || refusedModules.contains(module) {
            problems.append(Violation(location: path, message: "the fixture has no passing import of \(module)"))
        }
        return problems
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
    static let readerModules: Set<String> = ["SightSampling", "SightSamplingLive"]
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

/// SightSampling has two targets, and the rule is restated for each (architecture §16.9). The compiler holds the
/// boundary between them: `SightSamplingLive` depends on `SightSampling`, never the other way round, so the pure code
/// cannot call a live reader or reach the system through one. What the compiler does not hold, this check does, on the
/// code with its comments and the text of its string literals taken out:
///
/// - **The pure target** (`pureFolder`: the pass, the scheduler, the gap rules, the seams and the rules the live
///   readers follow) reads nothing of the Mac, its settings, its clock or chance, which reach it only through the
///   seams. It imports no module but Foundation and the Sight modules architecture §3 allows it (`pureImports`): no
///   `Darwin`, no `os`, not the live target. `import Foundation` also brings in the system's C library and Dispatch, so
///   it may use none of demo mode's list (`DemoCheck.macReads`) or of `samplerReads` either.
/// - **The live target** (`liveFolder`: the live readers behind the seams, the only code in the package that calls
///   the system) may import the system modules in `liveImports` as well, and the pure target. It never uses what
///   `liveNeverReads` lists: arguments and environment values (hard rule 5), the undocumented calls the decisions leave
///   out, C functions declared by hand or looked up by their name, `sysctl` by name, a program started or a file
///   opened (each a way round the seams), and the validity check given a call of its own, which only its tests do. It
///   calls `sysctl` only in one file, `wrapperFile`, whose one call takes an enumeration of the allowed names: that
///   file calls it once, writes no number but zero, and names no `CTL_` or `KERN_` constant but those in
///   `wrapperNames`, so no number can spell `KERN_PROCARGS2`.
///
/// The check fails if a target's folder does not exist or holds no Swift file, if the wrapper's file does not exist,
/// or if the package's sources hold a folder that is neither target, since no rule would read it. It runs first on a
/// fixture of deliberate mistakes for each of the three readings (pure, live, the wrapper) and on folders that must
/// fail, and fails unless it refuses exactly the marked lines and those folders.
enum SamplingCheck {
    /// How a file is read: as the pure target's, as the live target's, or as the live target's `sysctl` wrapper.
    enum Kind {
        case pure
        case live
        case wrapper
    }

    static let sources = "Packages/SightSampling/Sources"
    /// The pure target's folder.
    static let pureFolder = sources + "/SightSampling"
    /// The live target's folder: the only code in SightSampling that calls the system.
    static let liveFolder = sources + "/SightSamplingLive"
    /// The live target's one file that calls `sysctl`.
    static let wrapperFile = liveFolder + "/KernelValue.swift"
    /// The `CTL_` and `KERN_` constants the wrapper may name: one process's record, and the limit on processes.
    static let wrapperNames: Set<String> = ["CTL_KERN", "KERN_PROC", "KERN_PROC_PID", "KERN_MAXPROC"]

    /// A fixture of deliberate mistakes: where it is, how it is read, and uses it must show refused.
    struct Fixture {
        let path: String
        let kind: Kind
        let needed: [String]
    }

    static let fixtures = [
        Fixture(
            path: "Scripts/fixtures/sampling-imports-violations.swift",
            kind: .pure,
            needed: [
                "Darwin", "SightSamplingLive", "proc_listpids", "Date()", "time(", "arc4random", "getrusage",
                "Data(contentsOf:", "Foundation.time", "clock(", "fopen", "open(", "NSDate", "timeIntervalSinceNow",
                "Date.timeIntervalSinceReferenceDate", "NSUUID()", "UUID.init()", "random", "rand", "drand48",
                "Darwin.time", "(time)(", "(clock)(", "XMLParser(contentsOf:", "Foundation.open",
            ]
        ),
        Fixture(
            path: "Scripts/fixtures/sampling-live-violations.swift",
            kind: .live,
            needed: [
                "KERN_PROCARGS2", "getenv", "@_silgen_name", "dlsym", "task_read_for_pid", "task_name_for_pid",
                "sysctlbyname", "sysctl", "posix_spawn", "popen", "Process", "fopen", "open", "FileHandle",
                "validity(of:guest,checkValidity:", "check(pid:1,checkValidity:", "check(pid:1){", "letcheckValidity",
                "NSDictionary(contentsOf:", "NSArray(contentsOfFile:", "AppleAnchorCheck.check",
                "XMLParser(contentsOf:", ".init(contentsOf:", "Bundle", "opendir", "fts_open", "readlink", "creat",
                "shm_open", "URLSession", "connect(", "Darwin.open", "Darwin.system", "AppleAnchorCheck.validity",
                "app(at:url){", "letcheckFileValidity", "checkFileValidity:", "AppleAnchorCheck.app",
            ]
        ),
        Fixture(
            path: "Scripts/fixtures/sampling-sysctl-wrapper-violations.swift",
            kind: .wrapper,
            needed: ["49", "KERN_PROCARGS2", "sysctl"]
        ),
    ]
    /// A folder that must not exist: the rule pointed at it must fail, not pass having scanned nothing.
    static let missingFixture = "Scripts/fixtures/sampling-imports-no-such-folder"
    /// A folder that exists and holds no Swift file: the rule pointed at it must fail too.
    static let noSwiftFixture = "Scripts/fixtures/sampling-imports-no-swift"
    static let pureImports: Set<String> = ["Foundation", "SightCore", "SightNet", "SightActorsCore"]
    /// What the live target may import beyond `pureImports`: the pure target, the system calls (`Darwin`), the
    /// signature check (`Security`), and the signing queue's serial queue and lock (`Dispatch`, `Synchronization`).
    static let liveImports: Set<String> = pureImports.union([
        "SightSampling", "Darwin", "Dispatch", "Security", "Synchronization",
    ])
    /// How the fixture marks a line the rule must refuse.
    static let mark = "// expect: refused"

    static func run(root: URL) -> [Violation] {
        guard let pure = compiled(pureReads), let live = compiled(liveNeverReads) else {
            return [Violation(
                location: "Scripts/check-imports.swift",
                message: "a SightSampling pattern does not compile"
            )]
        }
        var violations = selfTest(root: root, pure: pure, live: live) + folderSelfTest(root: root)
        let missing = [pureFolder, liveFolder].compactMap { missingFolder($0, root: root) }
            + missingFile(wrapperFile, root: root) + otherFolders(in: sources, root: root)
        guard missing.isEmpty else { return violations + missing }
        for file in ImportCheck.swiftFiles(in: root.appending(path: sources)) {
            let path = ImportCheck.relativePath(of: file, root: root)
            guard let text = try? String(contentsOf: file, encoding: .utf8) else {
                violations.append(Violation(location: path, message: "could not read the file"))
                continue
            }
            let kind: Kind = path == wrapperFile ? .wrapper : path.hasPrefix(liveFolder + "/") ? .live : .pure
            violations += refused(in: text, kind: kind, pure: pure, live: live).map { line in
                Violation(location: "\(path):\(line.number)", message: message(line, kind: kind))
            }
        }
        return violations
    }

    /// What a violation says, by the target it was found in.
    static func message(_ line: RefusedLine, kind: Kind) -> String {
        switch (kind, line.module) {
        case let (.pure, module?):
            "SightSampling may not import \(module): its pass and seams read nothing of the Mac, and the live "
                + "readers are SightSamplingLive's (architecture §16.9)"
        case let (_, module?):
            "SightSamplingLive may not import \(module) (architecture §16.9)"
        case (.pure, nil):
            "SightSampling may not use \(line.what) (\(line.written)): its pass and seams read nothing of the Mac "
                + "(architecture §16.9)"
        case (_, nil):
            "SightSamplingLive never uses \(line.what) (\(line.written)) (architecture §16.9)"
        }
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

    /// One line the rule refuses: an import of a module it may not import, or a use of something it may not use, with
    /// how it was written.
    struct RefusedLine {
        let number: Int
        let module: String?
        let what: String
        let written: String
    }

    /// Everything the rules for `kind` refuse in a file's text.
    static func refused(
        in text: String,
        kind: Kind,
        pure: [(what: String, pattern: NSRegularExpression)],
        live: [(what: String, pattern: NSRegularExpression)]
    ) -> [RefusedLine] {
        let code = SourceCleaner.clean(text, keepingStrings: false)
        let imports = refusedImports(in: code, allowed: kind == .pure ? pureImports : liveImports).map { line in
            RefusedLine(number: line.number, module: line.module, what: "", written: line.module)
        }
        let reads = refusedReads(in: code, kind == .pure ? pure : live)
        let calls: [RefusedLine] = switch kind {
        case .pure:
            []
        case .live:
            sysctlCalls(in: code).map { found in
                RefusedLine(
                    number: found.number,
                    module: nil,
                    what: "sysctl outside its one wrapper, \(wrapperFile), which takes only the allowed names",
                    written: found.written
                )
            }
        case .wrapper:
            wrapperReads(in: code)
        }
        return imports + reads + calls
    }

    /// Each use of something in `reads`, by line, in code with its comments and the text of its strings taken out.
    static func refusedReads(
        in code: String,
        _ reads: [(what: String, pattern: NSRegularExpression)]
    ) -> [RefusedLine] {
        var found: [RefusedLine] = []
        for read in reads {
            for match in read.pattern.matches(in: code, range: NSRange(code.startIndex..., in: code)) {
                guard let range = Range(match.range, in: code) else { continue }
                found.append(RefusedLine(
                    number: DemoCheck.line(of: range.lowerBound, in: code),
                    module: nil,
                    what: read.what,
                    written: code[range].split(whereSeparator: \.isWhitespace).joined()
                ))
            }
        }
        return found
    }

    /// Each match of a pattern in code, by line, with how it was written. A pattern that does not compile matches on
    /// line 1, so that the self-test fails rather than pass having looked for nothing.
    static func matches(of pattern: String, in code: String) -> [(number: Int, written: String)] {
        guard let expression = try? NSRegularExpression(pattern: pattern) else { return [(1, pattern)] }
        return expression.matches(in: code, range: NSRange(code.startIndex..., in: code)).compactMap { match in
            guard let range = Range(match.range, in: code) else { return nil }
            return (DemoCheck.line(of: range.lowerBound, in: code), String(code[range]))
        }
    }

    /// Each use of `sysctl` itself; `sysctlbyname` and `sysctlnametomib` are refused everywhere by `liveNeverReads`.
    static func sysctlCalls(in code: String) -> [(number: Int, written: String)] {
        matches(of: #"\bsysctl\b"#, in: code)
    }

    /// What the wrapper may not do: call `sysctl` a second time, write a number other than zero, or name a `CTL_` or
    /// `KERN_` constant other than those in `wrapperNames`.
    static func wrapperReads(in code: String) -> [RefusedLine] {
        let second = sysctlCalls(in: code).dropFirst().map { found in
            RefusedLine(number: found.number, module: nil, what: "a second call to sysctl", written: found.written)
        }
        let integer = #"(?<![\w.])(?:0[xX][0-9a-fA-F_]+|0[bB][01_]+|0[oO][0-7_]+|[0-9][0-9_]*)(?![\w.])"#
        let numbers = matches(of: integer, in: code).filter { $0.written != "0" }.map { found in
            RefusedLine(
                number: found.number,
                module: nil,
                what: "a number in the sysctl wrapper, which could spell a name it may not read",
                written: found.written
            )
        }
        let names = matches(of: #"\b(?:CTL|KERN)_\w+"#, in: code).filter { !wrapperNames.contains($0.written) }
            .map { found in
                RefusedLine(
                    number: found.number,
                    module: nil,
                    what: "a sysctl name the wrapper may not read",
                    written: found.written
                )
            }
        return second + numbers + names
    }
}

/// What each SightSampling target may not use, as patterns on code with its comments and strings taken out.
extension SamplingCheck {
    /// A file read through any type's initializer that takes a file's contents (`Data(contentsOf:)`,
    /// `NSDictionary(contentsOf:)`, `XMLParser(contentsOf:)`, `.init(contentsOfFile:)` and the like).
    static let contentsOf = #"\b[A-Z]\w*\s*(?:\.\s*init\s*)?\(\s*contentsOf(?:File|URL)?\s*:|"#
        + #"\.\s*init\s*\(\s*contentsOf(?:File|URL)?\s*:"#

    /// The system's call to open a file, `open(path, flags)`, by its bare name. It takes two arguments or three, so a
    /// call with one is not the system's: it is a method of that name on a type of ours, called from inside the type.
    /// A call is taken to have one argument only where that can be read: no comma stands outside the parentheses in it,
    /// and they are nested at most three deep. Every other call is refused.
    static let systemOpen = #"(?<![.\w])(?<!func\s)open\s*\("#
        + #"(?!(?:[^(),]|\((?:[^()]|\((?:[^()]|\([^()]*\))*\))*\))*\))"#

    /// What the pure target may not use beyond demo mode's list, though `import Foundation` reaches it: the calls the
    /// live readers make, threads and timers, the C library's clock and the process's own usage, the system clock by
    /// another name (`NSDate`, `timeIntervalSinceNow`), chance (the C library's too), files, and C functions declared
    /// by hand. A clock or file function taken as a value is refused where its spelling shows its name (through a
    /// module's name, or called through parentheses); see the script's header for what it cannot see.
    static let samplerReads: [(what: String, pattern: String)] = [
        (
            "a process, kernel or name call",
            #"\b(?:getpid|getppid|geteuid|getuid|getegid|getgid|kill|waitpid|wait4|waitid|posix_spawn\w*|v?fork|"#
                + #"exec[lv]\w*|kqueue|kevent\w*|errno|dlopen|dlsym|getaddrinfo|getnameinfo)\b"#
        ),
        ("a thread, a queue or a timer", #"\b(?:Dispatch\w+|Thread|OperationQueue|RunLoop|Timer|pthread_\w+)\b"#),
        (
            "the C library's clock or the process's own usage",
            #"(?<![.\w])(?<!func\s)(?<!case\s)(?:time|clock)\s*\(|\bgetrusage\b|"#
                + #"\b(?:Foundation|Darwin|Glibc|SwiftGlibc)\s*\.\s*(?:time|clock)\b|\(\s*(?:time|clock)\s*\)\s*\("#
        ),
        (
            "the system clock by another name",
            #"\bNSDate\b|\btimeIntervalSinceNow\b|\bDate\s*\.\s*timeIntervalSinceReferenceDate\b"#
        ),
        (
            "chance",
            #"\b(?:NS)?UUID\s*(?:\.\s*init\s*)?\(\s*\)|\bSystemRandomNumberGenerator\b|\.\s*random\s*\(|"#
                + #"\barc4random\w*|\b(?:rand|rand_r|srand|random|srandom|srandomdev|drand48|erand48|lrand48|"#
                + #"nrand48|mrand48|jrand48|srand48|seed48|lcong48)\b"#
        ),
        (
            "a file read",
            contentsOf + #"|\b(?:fopen|fdopen|freopen|popen|openat)\b|"# + systemOpen
                + #"|\b(?:Foundation|Darwin|Glibc|SwiftGlibc)\s*\.\s*open\b|\(\s*open\s*\)\s*\("#
        ),
        ("a C function declared by hand", #"@_silgen_name\b|@_cdecl\b|@_extern\b"#),
    ]

    /// What the pure target may not use: demo mode's list of what reads the Mac and its clock, and `samplerReads`.
    static let pureReads = DemoCheck.macReads + samplerReads

    /// What the live target never uses: arguments and environment values (hard rule 5), the undocumented calls for a
    /// task's ports and for the responsible process (decisions #18 (d) and #15), C functions declared by hand or looked
    /// up by their name, whose name a reader of the code cannot check, `sysctl` by name, whose string would hide what
    /// it reads, a program started or a file opened, either a way round the seams to what hard rule 5 forbids (a tool's
    /// output, a file under a process's folder), a connection made (hard rule 6), and the validity check given a call
    /// of its own (`AppleAnchorCheck.check(pid:checkValidity:)` or `validity(of:against:checkValidity:)` with that
    /// argument, or a closure after it, or either taken as a value, or a value of that name): the product uses the
    /// system's call, the default of `check(pid:checkValidity:)`, which hands it on under its own name, and only a test
    /// hands over another. A refused function taken as a value is refused where its spelling shows its name; see the
    /// script's header for what it cannot see.
    static let liveNeverReads: [(what: String, pattern: String)] = [
        (
            "arguments or environment values (hard rule 5)",
            #"\bKERN_PROCARGS\w*|\bKERN_PROC_ARGS\b|\bgetenv\b|\benviron\b|\b_NSGetEnviron\b|\b_NSGetArgv\b|"#
                + #"\bProcessInfo\b"#
        ),
        (
            "an undocumented call (decisions #15 and #18)",
            #"\btask_(?:name_|read_|inspect_)?for_pid\b|\bresponsibility_\w+"#
        ),
        (
            "a C function declared by hand, or looked up by its name",
            #"@_silgen_name\b|@_cdecl\b|@_extern\b|\bdl(?:sym|open)\b"#
        ),
        ("sysctl by name, which hides in a string what it reads", #"\bsysctl(?:byname|nametomib)\b"#),
        (
            "a program started, whose arguments and environment it would choose and whose output it would read "
                + "(hard rule 5)",
            #"\bposix_spawn\w*|\bpopen\b|\bProcess\b|\bNSTask\b|\b(?:v?fork|execv\w*|execl\w*)\b|"#
                + #"(?<![.\w])(?<!func\s)system\b(?![ \t]*(?:\w|:))|"#
                + #"\b(?:Foundation|Darwin|Glibc|SwiftGlibc)\s*\.\s*system\b"#
        ),
        (
            "a file opened, a way round the seams to what the live readers may read (hard rule 5)",
            #"\b(?:fopen|fdopen|freopen|openat|open_dprotected_np|openbyid_np|opendir|fdopendir|readdir\w*|"#
                + #"scandir\w*|fts_open\w*|ftw|nftw|readlink\w*|realpath\w*|creat|shm_open|mkfifo\w*|mkstemp\w*|"#
                + #"mkdtemp|getattrlist\w*|getdirentries\w*|searchfs|fsgetpath)\b|"#
                + #"(?<![.\w])(?<!func\s)open\b(?![ \t]*(?:\w|:))|"#
                + #"\b(?:Foundation|Darwin|Glibc|SwiftGlibc)\s*\.\s*open\b|"#
                + #"\bFileHandle\b|\bFileManager\b|\bInputStream\b|\b(?:NS|CF)?Bundle\w*\b|"# + contentsOf
        ),
        (
            "a connection made, which the live readers never make (hard rule 6)",
            #"\b(?:URLSession\w*|NSURLSession\w*|NSURLConnection|URLRequest|NSURLRequest|NWConnection|NWListener|"#
                + #"NWBrowser|CFSocket\w*|CFStream\w*|getaddrinfo|gethostbyname\w*)\b|"#
                + #"(?<![.\w])(?<!func\s)(?:socket|connect|bind|sendto|sendmsg)\s*\("#
        ),
        (
            "the validity check given a call of its own, which only a test may do",
            #"\b(?:validity\s*\(\s*of|check\s*\(\s*pid)\s*:[^()]*(?:\([^()]*\)[^()]*)*\bcheckValidity\s*:"#
                + #"(?!\s*(?:checkValidity|ValidityCall)\b)|"#
                + #"\b(?:validity\s*\(\s*of|check\s*\(\s*pid)\s*:[^()]*(?:\([^()]*\)[^()]*)*\)\s*\{|"#
                + #"\b(?:let|var)\s+checkValidity\b|"#
                + #"\bAppleAnchorCheck\s*\.\s*(?:validity|check)\b(?!\s*\()"#
        ),
        (
            "the validity check of an app on the disk given a call of its own, which only a test may do",
            #"\bcheckFileValidity\s*:(?!\s*(?:checkFileValidity|FileValidityCall)\b)|"#
                + #"\b(?:app\s*\(\s*at|fileValidity\s*\(\s*of)\s*:[^()]*(?:\([^()]*\)[^()]*)*\)\s*\{|"#
                + #"\b(?:let|var)\s+checkFileValidity\b|"#
                + #"\bAppleAnchorCheck\s*\.\s*(?:app|fileValidity)\b(?!\s*\()"#
        ),
    ]
}

/// The folders and files the SightSampling rule names, and its self-tests.
extension SamplingCheck {
    /// A violation when the folder the rule names does not exist or holds no Swift file: a rule that scans nothing
    /// proves nothing.
    static func missingFolder(_ folder: String, root: URL, rule: String = "SightSampling") -> Violation? {
        var isFolder: ObjCBool = false
        let url = root.appending(path: folder)
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder), isFolder.boolValue,
              !ImportCheck.swiftFiles(in: url).isEmpty
        else {
            return Violation(
                location: folder,
                message: "the \(rule) rule names a folder that does not exist or holds no Swift file"
            )
        }
        return nil
    }

    /// A violation when a file the rule names, such as the wrapper's, does not exist.
    static func missingFile(_ file: String, root: URL, rule: String = "SightSampling") -> [Violation] {
        guard !FileManager.default.fileExists(atPath: root.appending(path: file).path) else { return [] }
        return [Violation(location: file, message: "the \(rule) rule names a file that does not exist")]
    }

    /// A violation for each folder in `sources` that is neither target's: no rule would read its code.
    static func otherFolders(
        in sources: String,
        root: URL,
        targets: [String] = [pureFolder, liveFolder],
        message: String = "SightSampling's sources hold a folder that is neither of its two targets; give it a rule"
    ) -> [Violation] {
        let url = root.appending(path: sources)
        let names = (try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? []
        return names.sorted().compactMap { name in
            var isFolder: ObjCBool = false
            let path = sources + "/" + name
            guard FileManager.default.fileExists(atPath: url.appending(path: name).path, isDirectory: &isFolder),
                  isFolder.boolValue, !targets.contains(path)
            else { return nil }
            return Violation(location: path, message: message)
        }
    }

    /// Checks that the rule fails on a folder or file that does not exist, on a folder that holds no Swift file, and on
    /// sources that hold a folder that is neither target's: Scripts/fixtures, which holds `noSwiftFixture`.
    static func folderSelfTest(root: URL) -> [Violation] {
        guard !FileManager.default.fileExists(atPath: root.appending(path: missingFixture).path) else {
            return [Violation(
                location: missingFixture,
                message: "this path must not exist: the check uses its absence"
            )]
        }
        guard missingFolder(missingFixture, root: root) != nil, !missingFile(missingFixture, root: root).isEmpty else {
            return [Violation(
                location: missingFixture,
                message: "the SightSampling rule passed on a folder or file that does not exist"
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
        let fixtures = "Scripts/fixtures"
        guard otherFolders(in: fixtures, root: root).contains(where: { $0.location == noSwiftFixture }) else {
            return [Violation(
                location: fixtures,
                message: "the SightSampling rule passed on sources that hold a folder that is neither target's"
            )]
        }
        return []
    }

    /// Each import of a module not in `allowed`, by line, in code with its comments and strings taken out.
    static func refusedImports(in code: String, allowed: Set<String>) -> [(number: Int, module: String)] {
        guard let pattern = ImportCheck.importPattern else { return [(1, "an import the pattern cannot read")] }
        return pattern.matches(in: code, range: NSRange(code.startIndex..., in: code)).compactMap { match in
            guard let nameRange = Range(match.range(at: 1), in: code) else { return nil }
            let module = String(code[nameRange])
            guard !allowed.contains(module) else { return nil }
            return (DemoCheck.line(of: nameRange.lowerBound, in: code), module)
        }
    }

    /// Checks that the rule refuses exactly the marked lines of each fixture, read as its kind, and among them the
    /// uses the fixture names.
    static func selfTest(
        root: URL,
        pure: [(what: String, pattern: NSRegularExpression)],
        live: [(what: String, pattern: NSRegularExpression)]
    ) -> [Violation] {
        var violations: [Violation] = []
        for fixture in fixtures {
            guard let text = try? String(contentsOf: root.appending(path: fixture.path), encoding: .utf8) else {
                violations.append(Violation(location: fixture.path, message: "could not read the fixture"))
                continue
            }
            let marked = Set(text.components(separatedBy: "\n").enumerated().compactMap { offset, line in
                line.contains(mark) ? offset + 1 : nil
            })
            let found = refused(in: text, kind: fixture.kind, pure: pure, live: live)
            let lines = Set(found.map(\.number))
            var problems = marked.subtracting(lines).sorted().map { line in
                Violation(
                    location: "\(fixture.path):\(line)",
                    message: "the SightSampling rule missed this refused line"
                )
            }
            problems += lines.subtracting(marked).sorted().map { line in
                Violation(
                    location: "\(fixture.path):\(line)",
                    message: "the SightSampling rule refused a line with no mark"
                )
            }
            let shown = Set(found.map(\.written))
            for example in fixture.needed where !shown.contains(example) {
                problems.append(Violation(
                    location: fixture.path,
                    message: "the fixture has no refused use of \(example)"
                ))
            }
            if problems.isEmpty {
                print("Refused all \(marked.count) deliberate lines in \(fixture.path).")
            }
            violations += problems
        }
        return violations
    }
}

/// Two model packages are pure (architecture §3): the flow pipeline's model, SightFlows (M2-07), whose pipeline reads
/// time only through a clock it is given, and SightPolicy (M3-02), whose evaluator runs in the filter's path and must
/// answer the same for the same table, flow and moment.
///
/// Each has one target, which imports Foundation and the Sight modules its rule allows, and uses nothing the sampling
/// provider's pure target may not use (`SamplingCheck.pureReads`: no clock, no file, no system call, no chance) nor
/// what `furtherReads` adds. The rule is the sampling check's, read on the same cleaned code, proved for each package
/// on a fixture of its own that it must refuse line for line, and it fails if the target's folder is missing or empty,
/// or if the sources hold a folder that is not the target.
struct PureModelCheck {
    /// The package, which is also its one target.
    let name: String
    let imports: Set<String>
    let fixture: SamplingCheck.Fixture

    var sources: String {
        "Packages/\(name)/Sources"
    }

    var folder: String {
        "\(sources)/\(name)"
    }

    static let flows = PureModelCheck(
        name: "SightFlows",
        imports: ["Foundation", "SightCore", "SightNet", "SightActorsCore", "SightActorsSessions"],
        fixture: fixture("Scripts/fixtures/flows-imports-violations.swift", refusedModules: ["SightPolicy"])
    )

    static let policy = PureModelCheck(
        name: "SightPolicy",
        imports: ["Foundation", "SightCore", "SightNet", "SightActorsCore"],
        fixture: fixture(
            "Scripts/fixtures/policy-imports-violations.swift",
            refusedModules: ["SightActorsSessions", "SightFlows"]
        )
    )

    /// A fixture, with what its marked lines must hold: the modules this package may not import, and every name.
    private static func fixture(_ path: String, refusedModules: [String]) -> SamplingCheck.Fixture {
        SamplingCheck.Fixture(path: path, kind: .pure, needed: refusedModules + [
            "GRDB", "SwiftUI", "AppKit", "SightStore", "SightSampling", "SightExplain", "Darwin",
            "Date()", "ContinuousClock", "UUID()", "Data(contentsOf:", "FileManager", "ProcessInfo", "DispatchQueue",
            ".random(", "fopen", "open(", "time(", ".now", ".continuous", ".suspending", "Task.sleep", ".randomElement",
            ".shuffle", ".shuffled", "Bundle", "FileWrapper", "CommandLine", "currentDirectory", "homeDirectory",
            "temporaryDirectory", "checkResourceIsReachable", ".formatted(",
        ])
    }

    /// What a pure model may not use beyond the sampling provider's pure list (`SamplingCheck.pureReads`, which is
    /// left as it is): the clock, chance, files and the process's own arguments by the names Swift and Foundation also
    /// give them, and formatting, which reads the person's locale and time zone. Any member named `now`, `continuous`
    /// or `suspending` is refused, so a type of the package's own may not use those names.
    static let furtherReads: [(what: String, pattern: String)] = [
        ("the clock by another name", #"\.\s*(?:now|continuous|suspending)\b|\bTask\s*\.\s*sleep\b"#),
        ("chance by another name", #"\.\s*(?:randomElement|shuffled?)\b"#),
        (
            "a file, a folder or the program's own arguments",
            #"\b(?:NS|CF)?Bundle\w*\b|\bFileWrapper\b|\bCommandLine\b|"#
                + #"\b(?:currentDirectory|homeDirectory|temporaryDirectory)\w*|\bcheckResourceIsReachable\b"#
        ),
        ("formatting, which reads the person's locale and time zone", #"\.\s*formatted\s*\("#),
    ]

    func run(root: URL) -> [Violation] {
        guard let pure = SamplingCheck.compiled(SamplingCheck.pureReads + Self.furtherReads) else {
            return [Violation(
                location: "Scripts/check-imports.swift",
                message: "a pattern for the pure model packages does not compile"
            )]
        }
        var violations = selfTest(root: root, pure: pure)
        let missing = [SamplingCheck.missingFolder(folder, root: root, rule: name)].compactMap(\.self)
            + SamplingCheck.otherFolders(
                in: sources,
                root: root,
                targets: [folder],
                message: "\(name)'s sources hold a folder that is not its one target; give it a rule"
            )
        guard missing.isEmpty else { return violations + missing }
        for file in ImportCheck.swiftFiles(in: root.appending(path: sources)) {
            let path = ImportCheck.relativePath(of: file, root: root)
            guard let text = try? String(contentsOf: file, encoding: .utf8) else {
                violations.append(Violation(location: path, message: "could not read the file"))
                continue
            }
            violations += refused(in: text, pure: pure).map { line in
                Violation(location: "\(path):\(line.number)", message: message(line))
            }
        }
        return violations
    }

    func message(_ line: SamplingCheck.RefusedLine) -> String {
        if let module = line.module {
            return "\(name) may not import \(module): it is pure model code (architecture §3)"
        }
        return "\(name) may not use \(line.what) (\(line.written)): it reads no clock, file or system call "
            + "(architecture §3)"
    }

    /// Everything the rule refuses in a file's text.
    func refused(
        in text: String,
        pure: [(what: String, pattern: NSRegularExpression)]
    ) -> [SamplingCheck.RefusedLine] {
        let code = SourceCleaner.clean(text, keepingStrings: false)
        let imports = SamplingCheck.refusedImports(in: code, allowed: imports).map { line in
            SamplingCheck.RefusedLine(number: line.number, module: line.module, what: "", written: line.module)
        }
        return imports + SamplingCheck.refusedReads(in: code, pure)
    }

    /// Checks that the rule refuses exactly the fixture's marked lines, and among them the uses it names.
    func selfTest(root: URL, pure: [(what: String, pattern: NSRegularExpression)]) -> [Violation] {
        guard let text = try? String(contentsOf: root.appending(path: fixture.path), encoding: .utf8) else {
            return [Violation(location: fixture.path, message: "could not read the fixture")]
        }
        let marked = Set(text.components(separatedBy: "\n").enumerated().compactMap { offset, line in
            line.contains(SamplingCheck.mark) ? offset + 1 : nil
        })
        let found = refused(in: text, pure: pure)
        let lines = Set(found.map(\.number))
        var problems = marked.subtracting(lines).sorted().map { line in
            Violation(location: "\(fixture.path):\(line)", message: "the \(name) rule missed this refused line")
        }
        problems += lines.subtracting(marked).sorted().map { line in
            Violation(location: "\(fixture.path):\(line)", message: "the \(name) rule refused a line with no mark")
        }
        let shown = Set(found.map(\.written))
        for example in fixture.needed where !shown.contains(example) {
            problems.append(Violation(location: fixture.path, message: "the fixture has no refused use of \(example)"))
        }
        if problems.isEmpty {
            print("Refused all \(marked.count) deliberate lines in \(fixture.path).")
        }
        return problems
    }
}

/// The I/O registry holds a battery's serial number beside its cycle count, and a driver can be written to through it.
/// So SightVitals's sources reach it in two files only, each held to the calls it needs
/// (docs/engineering/vitals/README.md rule 9, decisions #42 A and #59): `DeviceRegistry.swift`, which hands an entry
/// over one key at a time, and the reader of drives, which walks their drivers and reads documented keys (M1-05).
/// Every other file may use IOKit's documented power sources interface and none of its other functions.
///
/// The HID event system is held the same way (decision #42 B). It carries what the keyboard and the pointer do beside
/// the temperatures. Only the eight functions that read a temperature may be named, in one file: four that the SDK's
/// headers declare, and four that no header does, which are looked up by name. None of them asks to be told of events.
///
/// One file connects to a driver, that of the System Management Controller, for the speed of the fans (decision #42 C).
/// It may open it, call its method and close it. What it sends is checked in that file, before the call, and by the
/// package's tests.
///
/// One file uses the library of energy counters, which no header declares, for the power of components (decision #42
/// D). The library reports on much else, some of it about devices nearby. So only the seven functions that list one
/// group, subscribe to channels of it and read them may be named, and only there. Which group and which channels is for
/// the package's tests.
///
/// It is a list of what is allowed, so a call that copies an entry whole, writes to it or, from any other file,
/// connects to a driver is refused with every other function not on the list. The rule is proved on a fixture for each
/// of the six readings, which it must refuse line for line. It fails if the sources' folder or one of the five files
/// does not exist.
enum RegistryCheck {
    static let sources = "Packages/SightVitals/Sources/SightVitals"
    /// The one file that reads undocumented keys, and names none itself: its callers do, where the tests see them.
    static let oneKeyFile = sources + "/DeviceRegistry.swift"
    /// The reader of drives.
    static let drivesFile = sources + "/Disk/DriveReader.swift"
    /// The one file that uses the HID event system.
    static let hidFile = sources + "/Temperature/HIDEventSystem.swift"
    /// The one file that connects to a driver.
    static let fansFile = sources + "/Fans/SMCConnection.swift"
    /// The one file that uses the library of energy counters.
    static let powerFile = sources + "/ComponentPower/ReportLibrary.swift"
    /// The files that look functions up by their names, which are in strings there.
    static let filesThatLookUp: Set<String> = [hidFile, powerFile]

    /// The functions each of the five files may use, the two that look one up, the HID system's two types, and the key
    /// under which the library of energy counters keeps a list's channels. Any other file may use none of these.
    static let allowedCalls: [String: Set<String>] = [
        oneKeyFile: [
            "IOServiceMatching", "IOServiceGetMatchingService", "IORegistryEntryCreateCFProperty", "IOObjectRelease",
        ],
        drivesFile: [
            "IOServiceMatching", "IOServiceGetMatchingServices", "IOIteratorNext", "IOIteratorIsValid",
            "IOIteratorReset", "IOObjectConformsTo", "IOObjectRelease", "IORegistryEntryGetRegistryEntryID",
            "IORegistryEntryGetChildIterator", "IORegistryEntryGetParentEntry", "IORegistryEntryCreateCFProperty",
        ],
        hidFile: [
            "dlopen", "dlsym", "IOHIDEventSystemClientCreate", "IOHIDEventSystemClientSetMatching",
            "IOHIDEventSystemClientCopyServices", "IOHIDServiceClientConformsTo", "IOHIDServiceClientCopyProperty",
            "IOHIDServiceClientGetRegistryID", "IOHIDServiceClientCopyEvent", "IOHIDEventGetFloatValue",
            "IOHIDEventSystemClient", "IOHIDServiceClient",
        ],
        fansFile: [
            "IOServiceMatching", "IOServiceGetMatchingService", "IOServiceOpen", "IOConnectCallStructMethod",
            "IOServiceClose", "IOObjectRelease",
        ],
        powerFile: [
            "dlopen", "dlsym", "IOReportCopyChannelsInGroup", "IOReportCreateSubscription", "IOReportCreateSamples",
            "IOReportChannelGetGroup", "IOReportChannelGetChannelName", "IOReportChannelGetUnitLabel",
            "IOReportSimpleGetIntegerValue", "IOReportChannels",
        ],
    ]

    /// Any name of IOKit's but the module's own, its constants' (`kIO…`), its types' (`io_…`), the documented power
    /// sources functions' (`IOPS…`), and those `lookedUpName` has.
    static let ioKitName = #"\bIO(?!Kit\b|PS[A-Z]|HID|Report)[A-Z]\w*"#
    /// Any name of the HID system's functions and types, or of the library of energy counters. Looked for in strings
    /// too, where a name to look up would be.
    static let lookedUpName = #"\bIO(?:HID|Report)\w*"#
    /// A function reached by a name that only the running program sees, or that is declared by hand.
    static let byName = #"@_silgen_name\b|@_cdecl\b|@_extern\b|\bdl(?:sym|open)\b|\bCFBundleGetFunctionPointer\w*"#

    /// A fixture of deliberate mistakes: where it is, the file it is read as, and uses it must show refused.
    struct Fixture {
        let path: String
        let readAs: String
        let needed: [String]
    }

    static let fixtures = [
        Fixture(
            path: "Scripts/fixtures/vitals-registry-elsewhere-violations.swift",
            readAs: sources + "/Example.swift",
            needed: [
                "IOServiceMatching", "IOServiceGetMatchingService", "IORegistryEntryCreateCFProperty",
                "IORegistryEntryCreateCFProperties", "IORegistryEntryFromPath", "IOPMCopyBatteryInfo", "dlsym",
                "dlopen", "@_silgen_name", "IOHIDEventSystemClientCreate", "IOHIDManagerCreate", "IOServiceOpen",
                "IOConnectCallStructMethod", "IOReportCreateSamples", "IOReportCopyChannelsInGroup",
            ]
        ),
        Fixture(
            path: "Scripts/fixtures/vitals-registry-one-key-violations.swift",
            readAs: oneKeyFile,
            needed: [
                "IORegistryEntryCreateCFProperties", "IORegistryEntrySearchCFProperty", "IORegistryEntrySetCFProperty",
                "IORegistryEntrySetCFProperties", "IOServiceOpen", "IOConnectCallStructMethod", "dlsym",
            ]
        ),
        Fixture(
            path: "Scripts/fixtures/vitals-registry-drives-violations.swift",
            readAs: drivesFile,
            needed: ["IORegistryEntryCreateCFProperties", "IORegistryEntrySetCFProperty", "IOServiceOpen"]
        ),
        Fixture(
            path: "Scripts/fixtures/vitals-hid-violations.swift",
            readAs: hidFile,
            needed: [
                "IOHIDEventSystemClientRegisterEventCallback", "IOHIDServiceClientSetProperty", "IOHIDManagerCreate",
                "IORegistryEntryCreateCFProperties", "IOServiceOpen", "@_silgen_name",
            ]
        ),
        Fixture(
            path: "Scripts/fixtures/vitals-smc-violations.swift",
            readAs: fansFile,
            needed: [
                "IOConnectCallMethod", "IOConnectCallScalarMethod", "IOConnectSetCFProperty",
                "IOServiceGetMatchingServices",
                "IORegistryEntryCreateCFProperty", "IOHIDEventSystemClientCreate", "dlsym",
            ]
        ),
        Fixture(
            path: "Scripts/fixtures/vitals-energy-violations.swift",
            readAs: powerFile,
            needed: [
                "IOReportCopyAllChannels", "IOReportCopyChannelsWithID", "IOReportMergeChannels", "IOReportIterate",
                "IOReportChannelGetDriverName", "IOHIDEventSystemClientCreate", "IORegistryEntryCreateCFProperties",
                "IOServiceOpen", "@_silgen_name",
            ]
        ),
    ]

    static func run(root: URL) -> [Violation] {
        var violations = selfTest(root: root)
        let rule = "SightVitals registry"
        let missing = [SamplingCheck.missingFolder(sources, root: root, rule: rule)].compactMap(\.self)
            + allowedCalls.keys.flatMap { SamplingCheck.missingFile($0, root: root, rule: rule) }
        guard missing.isEmpty else { return violations + missing }
        for file in ImportCheck.swiftFiles(in: root.appending(path: sources)) {
            let path = ImportCheck.relativePath(of: file, root: root)
            guard let text = try? String(contentsOf: file, encoding: .utf8) else {
                violations.append(Violation(location: path, message: "could not read the file"))
                continue
            }
            violations += refused(in: text, readAs: path).map { line in
                Violation(
                    location: "\(path):\(line.number)",
                    message: "this file may not use \(line.what) (\(line.written)): SightVitals reads the I/O registry "
                        + "one key at a time, through DeviceRegistry.swift, the HID event system only for "
                        + "temperatures, through HIDEventSystem.swift, connects to a driver only for the fans, through "
                        + "SMCConnection.swift, and reads energy counters only through ReportLibrary.swift "
                        + "(docs/engineering/vitals/README.md rule 9)"
                )
            }
        }
        return violations
    }

    /// Everything the rule refuses in the text of the file at this path.
    static func refused(in text: String, readAs path: String) -> [SamplingCheck.RefusedLine] {
        let code = SourceCleaner.clean(text, keepingStrings: false)
        // A file that looks functions up names them in strings.
        let codeAndStrings = SourceCleaner.clean(text, keepingStrings: true)
        let names = SamplingCheck.matches(of: ioKitName, in: filesThatLookUp.contains(path) ? codeAndStrings : code)
            + SamplingCheck.matches(of: lookedUpName, in: codeAndStrings)
        let allowed = allowedCalls[path] ?? []
        let calls = names.filter { !allowed.contains($0.written) }
        let hidden = SamplingCheck.matches(of: byName, in: code).filter { !allowed.contains($0.written) }
        return calls.map { found in
            SamplingCheck.RefusedLine(
                number: found.number, module: nil, what: what(found.written), written: found.written
            )
        } + hidden.map { found in
            SamplingCheck.RefusedLine(
                number: found.number,
                module: nil,
                what: "a C function declared by hand, or looked up by its name",
                written: found.written
            )
        }
    }

    /// What a refused IOKit function would do.
    static func what(_ name: String) -> String {
        switch name {
        case "IORegistryEntryCreateCFProperties":
            "a copy of a whole registry entry, which also holds what identifies the Mac"
        case _ where name.hasPrefix("IORegistryEntrySet") || name.hasPrefix("IOConnectSet"):
            "a write to the registry"
        case _ where name.hasPrefix("IOServiceOpen") || name.hasPrefix("IOConnect"):
            "a connection to a driver"
        case _ where name.hasPrefix("IOHID"):
            "a name of the HID system that is not on its list (`RegistryCheck.allowedCalls`)"
        case _ where name.hasPrefix("IOReport"):
            "a name of the library of energy counters that is not on its list (`RegistryCheck.allowedCalls`)"
        default:
            "an IOKit function that is not on its list (`RegistryCheck.allowedCalls`)"
        }
    }

    /// Checks that the rule refuses exactly the marked lines of each fixture, and among them the uses it names.
    static func selfTest(root: URL) -> [Violation] {
        fixtures.flatMap { fixture -> [Violation] in
            guard let text = try? String(contentsOf: root.appending(path: fixture.path), encoding: .utf8) else {
                return [Violation(location: fixture.path, message: "could not read the fixture")]
            }
            let marked = Set(text.components(separatedBy: "\n").enumerated().compactMap { offset, line in
                line.contains(SamplingCheck.mark) ? offset + 1 : nil
            })
            let found = refused(in: text, readAs: fixture.readAs)
            let lines = Set(found.map(\.number))
            let shown = Set(found.map(\.written))
            let problems = marked.subtracting(lines).sorted().map { line in
                Violation(location: "\(fixture.path):\(line)", message: "the registry rule missed this refused line")
            } + lines.subtracting(marked).sorted().map { line in
                Violation(location: "\(fixture.path):\(line)", message: "the registry rule refused a line with no mark")
            } + fixture.needed.filter { !shown.contains($0) }.map { example in
                Violation(location: fixture.path, message: "the fixture has no refused use of \(example)")
            }
            if problems.isEmpty {
                print("Refused all \(marked.count) deliberate lines in \(fixture.path).")
            }
            return problems
        }
    }
}

/// What the person said a program is, is kept by the program's checked signature and nothing else
/// (docs/engineering/actors-and-agents.md §5). Three things hold that beyond the types: only the store of the answers
/// may make a signature from stored text, only its statements may name its tables, and only it may run them.
enum AnswerCheck {
    /// The type, the store that reads it back, the rest of the store, and its statements.
    static let signature = "Packages/SightActors/Sources/SightActorsCore/ProgramSignature.swift"
    static let store = "Packages/SightStore/Sources/SightStore/ProgramAnswerStore.swift"
    static let debt = "Packages/SightStore/Sources/SightStore/ProgramAnswerStore+Debt.swift"
    static let statements = "Packages/SightStore/Sources/SightStore/StoreSQL+Answers.swift"

    /// The migrations, which run the one statement that makes the tables.
    static let migrations = "Packages/SightStore/Sources/SightStore/StoreMigrations.swift"
    static let making = "answers1"

    /// Where the repository's code is, and what in it is not the product's or a tool's: what is built, what others
    /// wrote, the fixtures of these checks, and tests, which make signatures of their own.
    static let folders = ["App", "Extensions", "Helper", "Packages", "Scripts"]
    static let skipped: Set<String> = [".build", "DerivedData", "fixtures", "Tests"]

    /// The label that shows the initializer for stored text, and the initializers taken as a value, which show none.
    static let storedLabel = #"\bstoredTeam\b"#
    static let initializerValue = #"\bProgramSignature\s*(?:\.\s*self\s*)?\.\s*init\b(?!\s*\()"#

    /// The answers' tables, in any case, as SQLite takes them, and also right after an escape such as `\n`. And the one
    /// package that runs SQL.
    static let table = "(?i)program_answer"
    static let storeSources = "Packages/SightStore/Sources/"

    static let fixture = "Scripts/fixtures/answers-violations.swift"

    /// Which of the statements a file may run.
    enum Statements {
        case none, making, every
    }

    /// How a file is held to the rule: by where it is.
    struct Place {
        let mayReadBack: Bool
        let mayNameTable: Bool
        let mayRun: Statements

        init(path: String) {
            let isElsewhere = !path.hasPrefix(storeSources)
            mayReadBack = path == signature || path == store
            mayNameTable = path == statements || isElsewhere
            mayRun = isElsewhere || [store, debt, statements].contains(path) ? .every
                : path == migrations ? .making : .none
        }

        init(mayReadBack: Bool, mayNameTable: Bool, mayRun: Statements) {
            self.mayReadBack = mayReadBack
            self.mayNameTable = mayNameTable
            self.mayRun = mayRun
        }
    }

    /// The names of the statements, as their file has them, so that a new one is held to the rule too.
    static func statementNames(root: URL) -> Set<String> {
        let text = (try? String(contentsOf: root.appending(path: statements), encoding: .utf8)) ?? ""
        let code = SourceCleaner.clean(text, keepingStrings: false)
        return Set(SamplingCheck.matches(of: #"\b(?:let|var|func)\s+\w+"#, in: code).compactMap { match in
            match.written.split(whereSeparator: \.isWhitespace).last.map(String.init)
        })
    }

    static func run(root: URL) -> [Violation] {
        let names = statementNames(root: root)
        var violations = selfTest(root: root, names: names) + placeViolations(root: root)
        for folder in folders {
            for file in swiftFiles(in: root.appending(path: folder)) {
                let path = ImportCheck.relativePath(of: file, root: root)
                guard let text = try? String(contentsOf: file, encoding: .utf8) else {
                    violations.append(Violation(location: path, message: "could not read the file"))
                    continue
                }
                violations += refused(in: text, at: Place(path: path), names: names).map { line in
                    Violation(location: "\(path):\(line.number)", message: line.message)
                }
            }
        }
        return violations
    }

    static let storedMessage = "only the store of the person's answers may make a program's signature from stored "
        + "text: anyone else has a process, and `ProgramSignature(of:)`"
    static let valueMessage = "`ProgramSignature.init` may not be taken as a value, which does not show whether it is "
        + "the one for stored text"
    static let tableMessage = "only \(statements) may name a table of the person's answers: no other statement "
        + "reads, changes or deletes one"
    static let runMessage = "only the store of the person's answers may run a statement of \(statements)"

    /// Everything the rule refuses in a file's text, with the names of the answers' statements. Few files outside the
    /// store's package hold a word of it, and only those are cleaned.
    static func refused(
        in text: String,
        at place: Place,
        names: Set<String>
    ) -> [(number: Int, message: String)] {
        var found: [(number: Int, message: String)] = []
        if !place.mayReadBack, text.contains("storedTeam") || text.contains("ProgramSignature") {
            let code = SourceCleaner.clean(text, keepingStrings: false)
            found += SamplingCheck.matches(of: storedLabel, in: code).map { ($0.number, storedMessage) }
            found += SamplingCheck.matches(of: initializerValue, in: code).map { ($0.number, valueMessage) }
        }
        guard !place.mayNameTable || place.mayRun != .every else { return found }
        let code = SourceCleaner.clean(text, keepingStrings: true)
        if !place.mayNameTable {
            found += SamplingCheck.matches(of: table, in: code).map { ($0.number, tableMessage) }
        }
        let others = switch place.mayRun {
        case .none: names
        case .making: names.subtracting([making])
        case .every: Set<String>()
        }
        if !others.isEmpty {
            let pattern = #"\b(?:"# + others.sorted().joined(separator: "|") + #")\b"#
            found += SamplingCheck.matches(of: pattern, in: code).map { ($0.number, runMessage) }
        }
        return found
    }

    /// A violation for each file the rule names that does not exist or does not hold what it alone may: the rule would
    /// then guard nothing.
    static func placeViolations(root: URL) -> [Violation] {
        let held = [
            (signature, storedLabel, false), (store, storedLabel, false), (statements, table, true),
            (debt, #"\bStoreSQL\s*\.\s*answers"#, false), (statements, #"\blet\s+"# + making + #"\b"#, false),
            (migrations, #"\bStoreSQL\s*\.\s*"# + making + #"\b"#, false),
        ]
        return held.flatMap { file, pattern, inStrings -> [Violation] in
            let missing = SamplingCheck.missingFile(file, root: root, rule: "answers")
            guard missing.isEmpty else { return missing }
            let text = (try? String(contentsOf: root.appending(path: file), encoding: .utf8)) ?? ""
            let code = SourceCleaner.clean(text, keepingStrings: inStrings)
            guard SamplingCheck.matches(of: pattern, in: code).isEmpty else { return [] }
            return [Violation(location: file, message: "the answers rule looks for \(pattern) here and finds none")]
        }
    }

    /// Every Swift file under a folder, but for what the rule skips.
    static func swiftFiles(in folder: URL) -> [URL] {
        guard let enumerator = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil) else {
            return []
        }
        var files: [URL] = []
        for case let url as URL in enumerator {
            if skipped.contains(url.lastPathComponent) {
                enumerator.skipDescendants()
            } else if url.pathExtension == "swift" {
                files.append(url)
            }
        }
        return files.sorted { $0.path < $1.path }
    }

    /// Checks that the rule refuses exactly the fixture's marked lines, and none of them where they are allowed. The
    /// migrations may run the statement that makes the tables, and are refused every other marked line.
    static func selfTest(root: URL, names: Set<String>) -> [Violation] {
        guard let text = try? String(contentsOf: root.appending(path: fixture), encoding: .utf8) else {
            return [Violation(location: fixture, message: "could not read the fixture")]
        }
        func numbers(where test: (String) -> Bool) -> Set<Int> {
            Set(text.components(separatedBy: "\n").enumerated().compactMap { test($1) ? $0 + 1 : nil })
        }
        func refusedLines(_ mayRun: Statements) -> Set<Int> {
            let place = Place(mayReadBack: false, mayNameTable: false, mayRun: mayRun)
            return Set(refused(in: text, at: place, names: names).map(\.number))
        }
        let marked = numbers { $0.contains(SamplingCheck.mark) }
        let lines = refusedLines(.none)
        var problems = marked.subtracting(lines).sorted().map { line in
            Violation(location: "\(fixture):\(line)", message: "the answers rule missed this refused line")
        }
        problems += lines.subtracting(marked).sorted().map { line in
            Violation(location: "\(fixture):\(line)", message: "the answers rule refused a line with no mark")
        }
        let makingLines = numbers { $0.contains(SamplingCheck.mark) && $0.contains(making) }
        if makingLines.isEmpty || refusedLines(.making) != marked.subtracting(makingLines) {
            problems.append(Violation(location: fixture, message: "the answers rule holds the migrations wrongly"))
        }
        let all = Place(mayReadBack: true, mayNameTable: true, mayRun: .every)
        if !refused(in: text, at: all, names: names).isEmpty {
            problems.append(Violation(location: fixture, message: "the answers rule refused what a place may hold"))
        }
        if marked.isEmpty {
            problems.append(Violation(location: fixture, message: "the fixture has no refused line"))
        }
        if problems.isEmpty {
            print("Refused all \(marked.count) deliberate lines in \(fixture).")
        }
        return problems
    }
}

/// That one file of the project reaches macOS's login items, that no package takes the person's own defaults or holds
/// any but where it is said here, and that SwiftUI saves nothing by itself (docs/engineering/views.md §17.1, §17.2). It
/// is read from every Swift file of the app, the filter, the helper and the packages, tests too, on code with its
/// comments and the text of its strings taken out. The tests of the app's own code are held as a package's are. They
/// compile the app's files (Tests/App), so they may not go through what there reaches either by itself.
enum LoginItemsCheck {
    /// What the rule looks for. The name of each is its mark in the fixture.
    enum Finding: String, CaseIterable {
        /// The framework that adds an app to the login items, and what of it does.
        case loginItems = "login items"
        /// The defaults of whoever runs the code: the person's, in the app and in a test alike.
        case ownDefaults = "own defaults"
        /// Any other defaults: made, handed over, or the type a value has.
        case defaults
        /// SwiftUI's own way to the defaults and to a window's saved state.
        case savedBySwiftUI = "saved by SwiftUI"
        /// What of the app's own reaches the login items or takes the person's defaults by itself.
        case throughTheApp = "through the app"
    }

    /// The one file that may reach the login items.
    static let loginItem = "App/LoginItem.swift"

    /// The files under Packages/ that may take the person's own defaults. Each is a test's, and leaves nothing there.
    /// Both set one value in a domain that lives in memory, for their own process, and that no file ever gets: the
    /// first how scroll bars show, the second a day that the update library asks for. What else the second keeps is a
    /// made-up app's, in a temporary folder.
    static let takeOwnDefaults = [
        "Packages/SightUI/Tests/SightUITests/GlanceWindowTests.swift",
        "Packages/SightUpdates/Tests/SightUpdatesTests/MadeUpApp.swift",
    ]

    /// The files under Packages/ that may hold defaults they are given or make: the one that has them keep Sight's
    /// settings, and its tests, whose defaults are in memory.
    static let holdDefaults = [
        "Packages/SightPresentation/Sources/SightPresentation/Settings/SettingsStorage.swift",
        "Packages/SightPresentation/Tests/SightPresentationTests/SettingsStorageTests.swift",
    ]

    /// The files of App/ that reach the login items or defaults of any kind, or make what does, each with the name of
    /// what does it there. A test of the app may use that name only as `Name(isDemo: true)`, which reaches neither.
    static let reachThem = [
        "App/AppDelegate.swift": "AppDelegate",
        "App/AppUpdates+App.swift": "AppUpdates.ofTheApp",
        loginItem: "LoginItem",
        "App/MainWindowController.swift": "MainWindowController",
        "App/SightApp.swift": "SightApp",
        "App/WindowsShare.swift": "WindowsShare",
    ]

    /// Where the product's code is, and what in it a build leaves there.
    static let folders = ["App", "Extensions", "Helper", "Packages", "Tests"]
    static let built: Set<String> = [".build", "DerivedData"]

    static let fixture = "Scripts/fixtures/login-items-violations.swift"

    /// What the fixture is read as, with what passes there: each file named above; a second file of the app's, the
    /// filter and the helper; a source of a package and a test of one; a test of the app's own code; and the names
    /// above in places where they give no leave, or in another spelling.
    static let readings: [(paths: [String], passing: Set<Finding>)] = [
        ([loginItem], [.loginItems, .ownDefaults, .defaults, .throughTheApp]),
        (takeOwnDefaults, [.ownDefaults, .defaults, .throughTheApp]),
        (holdDefaults, [.defaults, .throughTheApp]),
        ([
            "App/AppPlace.swift",
            "Extensions/NetworkFilter/main.swift",
            "Helper/main.swift",
            "App/Settings/LoginItem.swift",
            "app/loginitem.swift",
        ], [.ownDefaults, .defaults, .throughTheApp]),
        ([
            "Packages/SightPresentation/Sources/SightPresentation/Settings/LoginItemModel.swift",
            "Packages/SightPresentation/Tests/SightPresentationTests/LoginItemModelTests.swift",
            "Packages/SightUI/Sources/SightUI/Settings/LoginItem.swift",
            "Packages/SightUI/Sources/SightUI/Settings/SettingsStorage.swift",
        ], [.throughTheApp]),
        (["Tests/App/GlanceControllerTests.swift", "Tests/App/LoginItem.swift", "Tests/App/WindowsShare.swift"], []),
    ]

    static func run(root: URL) -> [Violation] {
        var violations = selfTest(root: root) + placeViolations(root: root) + listViolations(root: root)
            + ListedNamesCheck.run(root: root)
        for file in folders.flatMap({ swiftFiles(in: root.appending(path: $0)) }) {
            let path = ImportCheck.relativePath(of: file, root: root)
            guard let text = try? String(contentsOf: file, encoding: .utf8) else {
                violations.append(Violation(location: path, message: "could not read the file"))
                continue
            }
            violations += refused(in: text, readAs: path).map { line in
                Violation(location: "\(path):\(line.number)", message: line.message)
            }
        }
        return violations
    }

    /// `.standard` with nothing before it that says whose. Other types have one too, so it counts only where the line
    /// says that the defaults are meant.
    static let bareStandard = #"(?<![\w)\]}?!>`])\.\s*standard\b"#

    /// How a finding is written. The person's own defaults are `UserDefaults.standard`, or `.standard` alone: after the
    /// type's name, on its line or first in what the line opens, and where it is given to what is called defaults or
    /// storage, or taken in its place. What of the app's reaches them is written by its name, or as `.init(isDemo:)`
    /// alone, where the type is known.
    static func pattern(of finding: Finding) -> String {
        switch finding {
        case .loginItems: #"\b(?:ServiceManagement|SMAppService|SMLoginItemSetEnabled)\b"#
        case .ownDefaults:
            #"\bUserDefaults\s*\.\s*standard\b"#
                + #"|\bUserDefaults\b[^\n]*(?:[{(\[=]\s*)?"# + bareStandard
                + #"|\b(?:\w*[dD]efaults|storage)\s*(?:[:=]|\?\?)\s*(?:[^,;(){}=\n]*[?:]\s*)?"# + bareStandard
        case .defaults:
            #"\b(?:UserDefaults\b(?!\s*\.\s*standard\b)|NSUserDefaultsController\b|CFPreferences\w+)"#
        case .savedBySwiftUI: #"\b(?:AppStorage|SceneStorage|defaultAppStorage)\b"#
        case .throughTheApp: throughTheApp()
        }
    }

    /// What of the app's reaches them, as a test may not write it, or where only `next` follows its name.
    static func throughTheApp(next: String = "") -> String {
        let names = reachThem.values.sorted().map(NSRegularExpression.escapedPattern(for:)).joined(separator: "|")
        return #"\b(?:"# + names + #")\b"# + next + #"(?!\s*\(\s*isDemo\s*:\s*true\s*\))"#
            + #"|\.\s*init\s*\(\s*isDemo\s*:(?!\s*true\s*\))"#
    }

    /// Whether a file may hold a finding.
    static func passes(_ finding: Finding, in path: String) -> Bool {
        let isOfTheTests = path.hasPrefix("Tests/")
        let mayTakeDefaults = !path.hasPrefix("Packages/") && !isOfTheTests
        return switch finding {
        case .loginItems: path == loginItem
        case .ownDefaults: mayTakeDefaults || takeOwnDefaults.contains(path)
        case .defaults: mayTakeDefaults || (takeOwnDefaults + holdDefaults).contains(path)
        case .savedBySwiftUI: false
        case .throughTheApp: !isOfTheTests
        }
    }

    /// Why a finding is refused, and what to do in its place.
    static func message(for finding: Finding) -> String {
        switch finding {
        case .loginItems:
            "only \(loginItem) may reach macOS's login items: everything else is given a `LoginItemService`, so that "
                + "no test can change what opens at login"
        case .ownDefaults:
            "no package and no test takes the person's own defaults: the app hands them to `AppSettings`, and a test "
                + "keeps what it needs in memory"
        case .defaults:
            "only the files this rule names may hold defaults in a package or a test: a setting is kept through "
                + "`SettingsStorage`, which a test plays in memory"
        case .savedBySwiftUI:
            "SwiftUI would write into the person's defaults by itself, in demo mode and in a test too: a setting goes "
                + "through `AppSettings`, and Sight saves no other state of a view"
        case .throughTheApp:
            "this reaches the login items or takes the person's own defaults by itself, which no test may: "
                + "`WindowsShare(isDemo: true)` does neither, and a `LoginItemService` can be played"
        }
    }

    /// Everything the rule refuses in a file's text.
    static func refused(in text: String, readAs path: String) -> [(number: Int, message: String)] {
        lines(with: Finding.allCases.filter { !passes($0, in: path) }, in: text).map {
            ($0.number, message(for: $0.finding))
        }
    }

    /// The lines of a file's text that hold one of these findings. Few files hold a word of any, and only those are
    /// cleaned.
    static func lines(with findings: [Finding], in text: String) -> [(number: Int, finding: Finding)] {
        let words = [
            "ServiceManagement", "SMAppService", "SMLoginItem", "UserDefaults", "CFPreferences", "AppStorage",
            "SceneStorage", "standard", "isDemo",
        ] + reachThem.values
        guard words.contains(where: text.contains) else { return [] }
        let code = SourceCleaner.clean(text, keepingStrings: false)
        return findings.flatMap { finding in
            SamplingCheck.matches(of: pattern(of: finding), in: code).map { ($0.number, finding) }
        }
    }

    /// Whether a file of App/ with this text has to be in `reachThem`: it reaches the login items or defaults of any
    /// kind, or makes what does, whose name an argument or a member follows there. The name of a type alone does not.
    static func isForTheList(_ text: String) -> Bool {
        let makes = throughTheApp(next: #"(?=\s*[(.])"#)
        // AppKit reads and writes the person's own defaults for a named frame, even without a section preference.
        let frame = #"\b(?:saveFrame|setFrameUsingName|setFrameAutosaveName)\s*\("#
        let code = SourceCleaner.clean(text, keepingStrings: false)
        return !lines(with: [.loginItems, .ownDefaults, .defaults], in: text).isEmpty
            || !SamplingCheck.matches(of: makes, in: code).isEmpty
            || !SamplingCheck.matches(of: frame, in: code).isEmpty
    }

    /// A violation for each file of App/ that has to be in `reachThem` and is not, since a test could go through it,
    /// and for each that is there and does not have to be.
    static func listViolations(root: URL) -> [Violation] {
        let found = swiftFiles(in: root.appending(path: "App")).filter { file in
            isForTheList((try? String(contentsOf: file, encoding: .utf8)) ?? "")
        }
        let paths = Set(found.map { ImportCheck.relativePath(of: $0, root: root) })
        let list = "`LoginItemsCheck.reachThem` in Scripts/check-imports.swift"
        let missing = "it reaches the login items or the defaults, or makes what does: name what does so in \(list), "
            + "so that no test of the app goes through it"
        let idle = "it does nothing of that for which it is in \(list)"
        return paths.symmetricDifference(reachThem.keys).sorted().map { path in
            Violation(location: path, message: paths.contains(path) ? missing : idle)
        }
    }

    /// A violation if a file that the rule names does not exist, or if the first does not reach the login items: the
    /// rule would then guard nothing.
    static func placeViolations(root: URL) -> [Violation] {
        let missing = ([loginItem] + takeOwnDefaults + holdDefaults).flatMap {
            SamplingCheck.missingFile($0, root: root, rule: "login items")
        }
        guard missing.isEmpty else { return missing }
        let text = (try? String(contentsOf: root.appending(path: loginItem), encoding: .utf8)) ?? ""
        let code = SourceCleaner.clean(text, keepingStrings: false)
        guard SamplingCheck.matches(of: pattern(of: .loginItems), in: code).isEmpty else { return [] }
        return [Violation(location: loginItem, message: "the login items rule finds no use of them here")]
    }

    /// Checks that the rule refuses exactly the fixture's marked lines, by which file the fixture is read as.
    static func selfTest(root: URL) -> [Violation] {
        guard let text = try? String(contentsOf: root.appending(path: fixture), encoding: .utf8) else {
            return [Violation(location: fixture, message: "could not read the fixture")]
        }
        var marked: [Finding: Set<Int>] = [:]
        for finding in Finding.allCases {
            marked[finding] = FileImportCheck.lines(of: text, marked: "// expect: \(finding.rawValue)")
        }
        var problems = Finding.allCases.filter { marked[$0, default: []].isEmpty }.map {
            Violation(location: fixture, message: "the fixture has no line marked `expect: \($0.rawValue)`")
        }
        for reading in readings {
            let refused = marked.filter { !reading.passing.contains($0.key) }.values.reduce(into: Set()) {
                $0.formUnion($1)
            }
            problems += reading.paths.flatMap { check(text, readAs: $0, refused: refused) }
        }
        // What is refused everywhere needs no list.
        problems += unlisted(in: text, marked: marked.filter { $0.key != .savedBySwiftUI }.values.flatMap(\.self))
        if problems.isEmpty {
            print("Refused all \(marked.values.map(\.count).reduce(0, +)) deliberate lines in \(fixture), each but "
                + "where it may stand.")
        }
        return problems
    }

    /// A violation for each of these lines of the fixture that would not put a file of App/ on the list by itself. It
    /// is read with the line after it, where some of them go on.
    static func unlisted(in text: String, marked numbers: [Int]) -> [Violation] {
        let all = text.components(separatedBy: "\n")
        return numbers.sorted().filter { number in
            !isForTheList(all[(number - 1)...].prefix(2).joined(separator: "\n"))
        }.map {
            Violation(location: "\(fixture):\($0)", message: "a file of App/ with this line alone would not be listed")
        }
    }

    /// Checks that the rule refuses exactly these lines of the fixture, read as the file at a path.
    static func check(_ text: String, readAs path: String, refused lines: Set<Int>) -> [Violation] {
        let found = Set(refused(in: text, readAs: path).map(\.number))
        return lines.subtracting(found).sorted().map {
            Violation(location: "\(fixture):\($0)", message: "read as \(path), the login items rule missed this line")
        } + found.subtracting(lines).sorted().map {
            Violation(location: "\(fixture):\($0)", message: "read as \(path), the login items rule refused this line")
        }
    }

    /// Every Swift file under a folder, but for what a build leaves there.
    static func swiftFiles(in folder: URL) -> [URL] {
        files(in: folder).filter { $0.pathExtension == "swift" }
    }

    /// Every file and folder under a folder, but for what a build leaves there.
    static func files(in folder: URL) -> [URL] {
        guard let enumerator = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil) else {
            return []
        }
        var files: [URL] = []
        for case let url as URL in enumerator {
            if built.contains(url.lastPathComponent) {
                enumerator.skipDescendants()
            } else {
                files.append(url)
            }
        }
        return files.sorted { $0.path < $1.path }
    }
}

/// That each name in `LoginItemsCheck.reachThem` is declared in the file it stands for. Once a type there gets another
/// name, that rule looks for a word that no code has, and a test could go through the new one.
enum ListedNamesCheck {
    /// Made-up files that declare what a name of the list stands for.
    static let declaring: [(name: String, text: String)] = [
        ("WindowsShare", "struct WindowsShare {}"),
        ("WindowsShare", "@MainActor\nfinal class WindowsShare: NSObject {}"),
        ("AppUpdates.ofTheApp", "extension AppUpdates {\n    static func ofTheApp(isDemo: Bool) {}\n}"),
    ]

    /// Made-up files that do not: the old name is in a comment, in a text, in a longer name, in use or an alias; the
    /// type is declared elsewhere and only added to here; or the type is there and its member is not, or the other way
    /// round.
    static let lacking: [(name: String, text: String)] = [
        ("WindowsShare", "/// Once `struct WindowsShare`.\nstruct SharedParts {}"),
        ("WindowsShare", "struct SharedParts { let was = \"struct WindowsShare\" }"),
        ("WindowsShare", "struct WindowsShareParts {}"),
        ("WindowsShare", "struct SharedParts { let old = WindowsShare(isDemo: true) }"),
        ("WindowsShare", "struct SharedParts {}\ntypealias WindowsShare = SharedParts"),
        ("WindowsShare", "extension WindowsShare {\n    static let live = Self(isDemo: false)\n}"),
        ("AppUpdates.ofTheApp", "extension AppUpdates {\n    static func ofThisCopy() {}\n}"),
        ("AppUpdates.ofTheApp", "extension OpenWindows {\n    static func ofTheApp() {}\n}"),
    ]

    static func run(root: URL) -> [Violation] {
        selfTest() + LoginItemsCheck.reachThem.sorted { $0.key < $1.key }.compactMap { path, name in
            // A file that is not there is refused with the list itself.
            guard let text = try? String(contentsOf: root.appending(path: path), encoding: .utf8),
                  !declares(name, in: text)
            else { return nil }
            return Violation(
                location: path,
                message: "it declares no `\(name)`, the name by which `LoginItemsCheck.reachThem` in "
                    + "Scripts/check-imports.swift keeps the tests of the app away from it: write the one it has now"
            )
        }
    }

    /// Whether a file's text declares what a name of the list stands for: a type, or a type or an extension of it with
    /// the member after the dot. An alias does not count: what it stands for has a name of its own.
    static func declares(_ name: String, in text: String) -> Bool {
        let code = SourceCleaner.clean(text, keepingStrings: false)
        let parts = name.split(separator: ".").map { NSRegularExpression.escapedPattern(for: String($0)) }
        let (type, members) = (parts.first ?? "", parts.dropFirst())
        let types = members.isEmpty ? "class|struct|enum|actor" : "class|struct|enum|actor|extension"
        return ([#"\b(?:\#(types))\s+\#(type)\b"#] + members.map { #"\b(?:func|let|var)\s+\#($0)\b"# })
            .allSatisfy { !SamplingCheck.matches(of: $0, in: code).isEmpty }
    }

    /// Checks that `declares` finds each made-up declaration and takes nothing else for one.
    static func selfTest() -> [Violation] {
        let missed = declaring.filter { !declares($0.name, in: $0.text) }.map { ("missed the", $0) }
        let mistaken = lacking.filter { declares($0.name, in: $0.text) }.map { ("saw a", $0) }
        return (missed + mistaken).map { mistake, file in
            Violation(
                location: "Scripts/check-imports.swift",
                message: "the listed names rule \(mistake) declaration of `\(file.name)` in: "
                    + file.text.replacingOccurrences(of: "\n", with: " ")
            )
        }
    }
}

/// Only tests are built from a package's folder Tests, which the rule on requests over the network does not read: a
/// target that ships could ask for anything from there. The one other target that may be is named here.
/// The rule runs on made-up manifests too, and fails unless it refuses each deliberate mistake and lets the right ones
/// through.
enum TestsFolderCheck {
    /// By package, a program that a test starts, and its folder. SightStore's crash test kills this one part-way
    /// through a write. Nothing links it: no target but a test may depend on a program (`ImportCheck.checkTarget`).
    static let programs = [
        "SightStore": (target: "SightStoreCrashWriter", path: "Tests/SightStoreCrashWriter"),
    ]

    static func check(_ manifest: PackageManifest, packageName: String, location: String) -> [Violation] {
        manifest.targets.filter { target in
            guard target.type != "test", !target.isBinary, reachesTests(target) else { return false }
            guard let program = programs[packageName], target.type == "executable" else { return true }
            return target.name != program.target || target.path != program.path || target.sources != nil
        }.map { target in
            Violation(
                location: location,
                message: "\(target.name) is not a test and is built from the folder Tests, which the rule on requests "
                    + "over the network does not read (docs/engineering/security-privacy.md §5)"
            )
        }
    }

    /// Whether a target compiles a file of the folder Tests, however its path is written: a part of it, or a folder
    /// that holds it.
    static func reachesTests(_ target: ManifestTarget) -> Bool {
        let folder = target.path ?? "Sources/\(target.name)"
        return (target.sources ?? ["."]).contains { source in
            var parts: [Substring] = []
            for part in "\(folder)/\(source)".split(separator: "/") where part != "." {
                if part != ".." {
                    parts.append(part)
                } else if parts.popLast() == nil {
                    return true
                }
            }
            // The disk of a Mac takes `tests` for `Tests`.
            return parts.first.map { $0.lowercased() == "tests" } ?? true
        }
    }

    /// A target made up, as a package's manifest gives it: a library of SightIPC's where nothing else is said.
    struct Case {
        var package = "SightIPC"
        var name = "SightIPC"
        var type = "regular"
        var path: String?
        var sources: [String]?

        var manifest: PackageManifest? {
            let target: [String: Any?] = ["name": name, "type": type, "path": path, "sources": sources]
            return ImportCheck.manifest(from: [
                "name": package, "dependencies": [[String: Any]](), "targets": [target.compactMapValues(\.self)],
            ])
        }
    }

    static let writer = Case(
        package: "SightStore", name: "SightStoreCrashWriter", type: "executable", path: "Tests/SightStoreCrashWriter"
    )

    static let passing = [
        writer,
        Case(),
        Case(path: "Sources/SightIPC/Tests"),
        Case(name: "SightIPCTests", type: "test"),
        Case(name: "Made", type: "test", path: "Tests/Made"),
    ]

    static let refused = [
        Case(name: writer.name, type: writer.type, path: writer.path),
        Case(package: writer.package, name: writer.name, path: writer.path),
        Case(package: writer.package, name: writer.name, type: writer.type, path: "Tests"),
        Case(package: writer.package, name: writer.name, type: writer.type, path: writer.path, sources: ["../Made"]),
        Case(package: writer.package, name: "Made", type: writer.type, path: writer.path),
        Case(path: "Tests/SightIPC"),
        Case(path: "./Tests/SightIPC/"),
        Case(path: "Sources/../Tests/SightIPC"),
        Case(path: "tests/SightIPC"),
        Case(path: "Tests"),
        Case(path: "."),
        Case(path: ".", sources: ["Sources/SightIPC", "Tests/Made.swift"]),
        Case(path: "../SightIPC/Tests"),
        Case(sources: ["../../Tests/Made.swift"]),
    ]

    static func selfTest() -> [Violation] {
        let location = "Scripts/check-imports.swift"
        func isRefused(_ test: Case) -> Bool? {
            guard let manifest = test.manifest, manifest.targets.count == 1 else { return nil }
            return !check(manifest, packageName: test.package, location: location).isEmpty
        }
        let wrong = passing.filter { isRefused($0) != false } + refused.filter { isRefused($0) != true }
        if wrong.isEmpty {
            print("Refused all \(refused.count) deliberate manifests that build more than tests from the folder Tests.")
        }
        return wrong.map {
            Violation(location: location, message: "the rule on the folder Tests is wrong about \($0)")
        }
    }
}

/// Refuses the ways we know for Sight's own code to ask the network for anything but what is named here, each by its
/// file and its reason (docs/engineering/security-privacy.md §5, "Requests over the network"). It is a list of ways,
/// not a proof. It reads every Swift file of the app, the filter, the helper and the packages, but not their tests, as
/// code with its comments and the text of its strings taken out.
enum NetworkRequestCheck {
    /// What the rule looks for. The name of each is its mark in the fixture.
    enum Finding: String, CaseIterable {
        /// A module whose work is to ask the network, or that asks by itself for what it shows.
        case module
        /// What asks, by its name.
        case request
        /// A socket made by hand, or a host looked up.
        case socket
        /// A read that takes any address, a file's and a server's alike.
        case anyAddress = "any address"
        /// Another program, started or handed an address.
        case anotherProgram = "another program"
        /// What to call or to make, found by its name in a string, which is not read here.
        case byName = "by name"
        /// An import that hands its module on to files that do not name it.
        case handedOn = "handed on"
    }

    /// What may stand in one file, and nowhere else.
    struct Exception {
        let file: String
        /// What is excused, written as it stands there, the text of its strings too. Only where a line breaks may
        /// differ, and what a comment says.
        let code: [String]
        /// Why it is no request of Sight's, or one that Sight says it makes.
        let reason: String
        /// Whether each may stand there once and no more.
        var isOnce = false
        /// The constant of `SightProduct` that `code` gives as the address: its value must be written out there.
        var address: String?
        /// Whether the file is still missing: its ticket is not on `main` yet, and takes this away as it brings the
        /// file. All of the above holds from then on.
        var isAwaited = false
    }

    static let fixture = "Scripts/fixtures/network-request-violations.swift"
    static let product = "Packages/SightCore/Sources/SightCore/SightProduct.swift"

    static func run(root: URL) -> [Violation] {
        func text(of path: String) -> String? {
            try? String(contentsOf: root.appending(path: path), encoding: .utf8)
        }
        var violations = selfTest(root: root) + placeViolations(exceptions, text: text)
        for file in LoginItemsCheck.folders.flatMap({ LoginItemsCheck.files(in: root.appending(path: $0)) }) {
            let path = ImportCheck.relativePath(of: file, root: root)
            if cannotRead(path) {
                violations.append(Violation(
                    location: path,
                    message: "the rule on requests over the network reads Swift, and cannot say what this file asks for"
                ))
            }
            guard file.pathExtension == "swift", reads(path) else { continue }
            guard let text = text(of: path) else {
                violations.append(Violation(location: path, message: "could not read the file"))
                continue
            }
            violations += refused(in: text, readAs: path).map { line in
                Violation(location: "\(path):\(line.number)", message: message(for: line.finding))
            }
        }
        return violations
    }

    /// Whether the rule reads a file: a package's tests may ask a server of their own on this Mac, and ship to nobody.
    static func reads(_ path: String) -> Bool {
        let folders = path.split(separator: "/")
        return !(folders.count > 2 && folders[0] == "Packages" && folders[2] == "Tests")
    }

    /// Endings of files that hold code, or bring it in, in a form the rule does not read.
    static let unreadEndings: Set<String> = [
        "a", "c", "cc", "cpp", "cxx", "dylib", "framework", "h", "hpp", "m", "mm", "modulemap", "o", "s", "swiftmodule",
        "tbd", "xcframework",
    ]

    /// Whether a file is one of those. It is refused in every one of the folders, a package's tests too.
    static func cannotRead(_ path: String) -> Bool {
        unreadEndings.contains(URL(filePath: path).pathExtension.lowercased())
    }

    /// Why a finding is refused.
    static func message(for finding: Finding) -> String {
        let what = switch finding {
        case .module: "this module asks the network, or has the system ask for it"
        case .request: "this asks the network, or opens a way to"
        case .socket: "a socket made by hand, or a host looked up, reaches the network"
        case .anyAddress: "this read takes a server's address as readily as a file's"
        case .anotherProgram: "another program would ask the network in Sight's place"
        case .byName: "this finds what to call by a name, which can be that of anything that asks the network"
        case .handedOn: "this hands a module on to files that do not name it, where nothing shows who asks the network"
        }
        return what + ": Sight asks for nothing but its updates, and what may stand is named by its file and its "
            + "reason in `NetworkRequestCheck.exceptions`, after a decision"
    }

    /// Everything the rule refuses in a file's text.
    static func refused(in text: String, readAs path: String) -> [(number: Int, finding: Finding)] {
        let source = Source(text)
        let excused = exceptions.filter { $0.file == path }.flatMap { exception in
            exception.code.flatMap { written in
                let places = places(of: written, in: source)
                return exception.isOnce ? Array(places.prefix(1)) : places
            }
        }
        return Finding.allCases.flatMap { finding in
            ranges(of: written[finding, default: ""], in: source.code).filter { place in
                !excused.contains { $0.lowerBound <= place.lowerBound && place.upperBound <= $0.upperBound }
            }.map { (DemoCheck.line(of: $0.lowerBound, in: source.code), finding) }
        }
    }

    /// Where the code of an exception stands: as code, not in a string or a comment, and with the text of its strings.
    static func places(of written: String, in source: Source) -> [Range<String.Index>] {
        let code = pattern(asWritten: SourceCleaner.clean(written, keepingStrings: false))
        return ranges(of: code, in: source.code).filter { place in
            !ranges(of: #"\A"# + pattern(asWritten: written), in: source.withStrings(from: place.lowerBound)).isEmpty
        }
    }

    /// Where a pattern matches. One that does not compile matches at the start, with nothing in it, so that the
    /// self-test fails rather than pass having looked for nothing.
    static func ranges(of pattern: String, in code: String) -> [Range<String.Index>] {
        guard let expression = try? NSRegularExpression(pattern: pattern) else {
            return [code.startIndex ..< code.startIndex]
        }
        return expression.matches(in: code, range: NSRange(code.startIndex..., in: code)).compactMap {
            Range($0.range, in: code)
        }
    }

    /// Code as it is written, with any space or line break where it has a space.
    static func pattern(asWritten code: String) -> String {
        let pieces = code.split(separator: " ").map { NSRegularExpression.escapedPattern(for: String($0)) }
        return #"(?<!\w)"# + pieces.joined(separator: #"\s+"#) + #"(?!\w)"#
    }
}

/// What may stand, each thing in its one file. Nothing is added here without a decision, and nothing wider than what
/// stands there.
extension NetworkRequestCheck {
    static let exceptions: [Exception] = [
        watching(in: "NetworkPathWatcher.swift", with: "NWPathMonitor"),
        watching(in: "NetworkPathState.swift", with: "NWPath"),
        Exception(
            file: "App/ActivityContext.swift",
            code: [
                "guard let url = bundle.url(forResource: name, withExtension: type), "
                    + "let data = try? Data(contentsOf: url)",
            ],
            reason: ofTheBundle,
            isOnce: true
        ),
        Exception(
            file: "App/Notices+Bundle.swift",
            code: [
                "Bundle.main.url(forResource: file.rawValue, withExtension: nil) "
                    + ".flatMap { try? String(contentsOf: $0, encoding: .utf8) }",
            ],
            reason: ofTheBundle,
            isOnce: true
        ),
        Exception(
            file: "Packages/SightUI/Sources/SightUI/Settings/GeneralSettingsView.swift",
            code: ["if let source = URL(string: SightProduct.repository) { Link(destination: source)"],
            reason: "the person's own browser goes to the repository's page, on their press; Sight makes no request",
            isOnce: true,
            address: "repository"
        ),
        Exception(
            file: "App/AppUpdates+App.swift",
            code: ["if let page = URL(string: SightProduct.downloadPage) { NSWorkspace.shared.open(page)"],
            reason: "the person's own browser goes to the download page, on their press; Sight makes no request",
            isOnce: true,
            address: "downloadPage"
        ),
        updating(in: "SparkleUpdater.swift"),
        updating(in: "UpdateConversation.swift"),
        updating(in: "UpdateFault+Library.swift"),
        updating(in: "UpdateLibrary.swift"),
        updating(in: "UpdateReport+Library.swift"),
        lookingUp(
            "ReportFunctions", of: "/usr/lib/libIOReport.dylib", in: "ComponentPower/ReportLibrary.swift",
            reason: "the system's own library that counts how much power the parts of this Mac use"
        ),
        lookingUp(
            "HIDFunctions", of: "/System/Library/Frameworks/IOKit.framework/IOKit",
            in: "Temperature/HIDEventSystem.swift",
            reason: "the system's own framework that reads the temperatures inside this Mac"
        ),
    ]

    static let ofTheBundle = "a file of the app's own bundle: the address is what the bundle gave for it"

    /// A file that is told of the Mac's network path, with the one type of the Network framework that it uses.
    static func watching(in file: String, with type: String) -> Exception {
        Exception(
            file: "Packages/SightVitals/Sources/SightVitals/Network/" + file,
            code: ["import Network", type],
            reason: "it hears from the system how the network path is, and opens nothing"
        )
    }

    /// A file that finds functions of one library of the system's by their names. Which library is held here, by its
    /// path. Which functions is not: a library also gives those of the ones it uses itself. SightVitals' tests hold
    /// that, since they compare each of these two files whole with a copy (`PinnedCodeTests`).
    static func lookingUp(_ functions: String, of library: String, in file: String, reason: String) -> Exception {
        Exception(
            file: "Packages/SightVitals/Sources/SightVitals/" + file,
            code: [
                #"guard let library = dlopen("\#(library)", RTLD_NOW) else { return nil } "#
                    + "return \(functions) { dlsym(library, $0) }",
            ],
            reason: reason,
            isOnce: true
        )
    }

    /// A file of the update package's that works with the update library.
    static func updating(in file: String) -> Exception {
        Exception(
            file: "Packages/SightUpdates/Sources/SightUpdates/" + file,
            code: ["import Sparkle"],
            reason: "the check for updates, and an update the person asks for: what Sight says it asks the network for",
            isOnce: true
        )
    }

    /// A violation for each file an exception names that is missing, or that no longer holds what is excused there: an
    /// exception for nothing is a way open to whoever comes next. One for a file that is there and still said to be
    /// awaited, since it could go again and nothing would say so. And one where an address is not written out.
    static func placeViolations(_ exceptions: [Exception], text: (String) -> String?) -> [Violation] {
        exceptions.flatMap { exception -> [Violation] in
            guard let found = text(exception.file) else {
                return exception.isAwaited ? [] : [Violation(
                    location: exception.file,
                    message: "the rule on requests over the network names a file that does not exist"
                )]
            }
            let source = Source(found)
            var violations = exception.code.filter { places(of: $0, in: source).isEmpty }.map {
                Violation(
                    location: exception.file,
                    message: "the rule on requests over the network excuses `\($0)` here (\(exception.reason)), and it "
                        + "does not stand here"
                )
            }
            if exception.isAwaited {
                violations.append(Violation(
                    location: exception.file,
                    message: "this file is here now: take `isAwaited` off its exception in `NetworkRequestCheck`"
                ))
            }
            guard let address = exception.address, !isWrittenOut(address, in: text(product) ?? "") else {
                return violations
            }
            return violations + [Violation(
                location: product,
                message: "`\(address)` is an address that \(exception.file) opens: it must be written out here as a "
                    + "constant, whole or after `repository`"
            )]
        }
    }

    /// Whether an address of `SightProduct` is a constant whose text can be read there: a string with nothing put into
    /// it, or the repository's address and such a string, with nothing after it that would change it. The name must be
    /// declared once in the file, so that no other type and no other branch of an `#if` has another value for it.
    static func isWrittenOut(_ name: String, in text: String) -> Bool {
        let source = Source(text)
        let declared = ranges(of: declaring(name), in: source.code)
        guard declared.count == 1, let place = declared.first else { return false }
        let declaration = source.withStrings(from: place.lowerBound)
        let start = #"\Astatic\s+let\s+"# + NSRegularExpression.escapedPattern(for: name) + #"\s*=\s*"#
        let whole = start + #""https://[^"\\\n]+""# + endOfValue
        let after = start + #"repository\s*\+\s*"/[^"\\\n]*""# + endOfValue
        guard ranges(of: whole, in: declaration).isEmpty else { return true }
        return name != "repository" && !ranges(of: after, in: declaration).isEmpty
            && isWrittenOut("repository", in: text)
    }

    /// What follows a value that ends where its string does, over any line breaks: the end of the file or of the type,
    /// or the first word of something else. An operator, a member and an `#if` with a member in it go on with the
    /// value, and so does a conversion.
    static let endOfValue = #"\s*(?:\z|\}|(?!(?:as|is)\b)[@A-Za-z])"#

    /// A name where it is declared: after the word that declares it, inside a pattern (`let (a, name)`), or further on
    /// in a list (`let a = 1, name = 2`).
    static func declaring(_ name: String) -> String {
        let name = "`?" + NSRegularExpression.escapedPattern(for: name) + #"(?!\w)`?"#
        return [
            #"(?:\bstatic\s+)?\b(?:actor|case|class|enum|func|let|protocol|struct|typealias|var)\s+"# + name,
            #"\b(?:let|var)\s*\([^()=]*(?<!\w)"# + name,
            #",\s*"# + name + #"\s*(?::[^=,\n]*)?=(?!=)"#,
        ].joined(separator: "|")
    }

    /// A file's text without its comments: as code alone, and with the text of its strings. But for that text the two
    /// are the same, character for character, so a place in one is the same place in the other.
    struct Source {
        let code: String
        private let text: String

        init(_ text: String) {
            self.text = text
            code = SourceCleaner.clean(text, keepingStrings: false)
        }

        /// The text with its strings, from a place in `code` on.
        func withStrings(from start: String.Index) -> String {
            let whole = SourceCleaner.clean(text, keepingStrings: true).unicodeScalars
            return String(whole.dropFirst(code.unicodeScalars.distance(from: code.startIndex, to: start)))
        }
    }
}

/// What the rule looks for. The lists are closed: a way to the network that is on none of them is not seen, and one
/// that is found missing is added here, with a line in the fixture.
extension NetworkRequestCheck {
    /// Each finding's ways, as one pattern. The names of the calls stand in it as one group: with each name's ways on
    /// their own, the scan took most of its time over them.
    static let written = Dictionary(uniqueKeysWithValues: Finding.allCases.map { finding in
        (finding, patterns(of: finding, calls: calling).joined(separator: "|"))
    })

    /// The system's modules that ask, or that load by themselves what an address names, and the update library.
    static let modules = [
        "AuthenticationServices", "AVFoundation", "AVKit", "CFNetwork", "CloudKit", "CoreLocation", "dnssd", "GameKit",
        "LinkPresentation", "MapKit", "MultipeerConnectivity", "Network", "NetworkExtension", "SafariServices",
        "Sparkle", "StoreKit", "WeatherKit", "WebKit",
    ]

    /// What asks, by how its name begins.
    static let requests = [
        "AsyncImage", "AVAsset", "AVPlayer", "AVURLAsset", "CFHost", "CFHTTP", "CFNetService", "CFReadStream",
        "CFSocket", "CFStream", "CFWriteStream", "DNSService", "getStreamsTo", "NetService", "NetworkBrowser",
        "NetworkConnection", "NetworkListener", "NSMutableURLRequest", "NSNetService", "NSPersistentCloudKitContainer",
        "NSUbiquitous", "NSURLConnection", "NSURLDownload", "NSURLProtocol", "NSURLRequest", "NSURLSession", "nw_",
        "NWBrowser", "NWConnection", "NWEndpoint", "NWEthernetChannel", "NWListener", "NWMulticastGroup",
        "NWParameters", "NWPath", "NWProtocol", "registerForRemoteNotifications", "SCNetworkConnection",
        "SCNetworkReachability", "SecTrustEvaluate", "SocketPort", "URLProtocol", "URLRequest", "URLSession",
        "WKWebView",
    ]

    /// The system's calls that reach another computer, by hand.
    static let socketCalls = ["connect", "connectx", "sendmsg", "sendto", "socket"]

    /// What looks up a host, by how its name begins.
    static let lookups = [
        "getaddrinfo", "gethostby", "getipnodeby", "getnameinfo", "res_nquery", "res_nsearch", "res_nsend", "res_query",
        "res_search", "res_send",
    ]

    /// What starts another program or hands it an address, by how its name begins.
    static let programs = [
        "HelpLink", "LSOpen", "NSAppleEventDescriptor", "NSAppleScript", "NSPerformService", "NSSharingService",
        "NSTask", "NSUserAppleScriptTask", "NSUserAutomatorTask", "NSUserScriptTask", "NSUserUnixTask", "openURL",
        "OpenURLAction", "OSAScript", "popen", "posix_spawn", "ShareLink",
    ]

    /// The system's calls that start another program.
    static let programCalls = [
        "execl", "execle", "execlp", "execv", "execve", "execvp", "execvP", "fork", "system", "vfork",
    ]

    /// The reads that take a server's address as readily as a file's. A collection's `append(contentsOf:)` and
    /// `insert(contentsOf:)` read nothing, and `contentsOfFile:` takes a path, which is always this Mac's.
    static let reads = [
        // `Data(contentsOf:)`, `NSString(contentsOfURL:)`, `XMLParser(contentsOf:)`: every type's, and through `init`.
        #"\b[A-Z]\w*\s*\(\s*contentsOf(?:URL)?\s*:"#,
        #"\.\s*init\s*\(\s*contentsOf(?:URL)?\s*:"#,
        // `NSImage(byReferencing:)`.
        #"\(\s*byReferencing(?:URL)?\s*:"#,
        // `InputStream(url:)`, which the system's readers of JSON and of property lists take.
        #"\b(?:NS)?InputStream\s*\(\s*(?:url|URL)\s*:"#,
        #"\bCGDataProvider\s*\(\s*url\s*:"#,
        #"\bCGImageSourceCreateWithURL\b"#,
        #"\bPDFDocument\s*\(\s*url\s*:"#,
        // `CGPDFDocument(_:)`, which takes an address with no label.
        #"\bCGPDFDocument\s*\("#,
        // Text made of a page, or of data read as a page, which loads the pictures it names.
        #"\bNS(?:Mutable)?AttributedString\s*\(\s*(?:url|html)\s*:"#,
        #"\bdocumentType\s*:\s*[\w.\s]*\.\s*html\b"#,
        // `URL.resourceBytes` and `URL.lines`. Much of ours has `lines`: these are where it is waited for, piece by
        // piece, and where what stands before it is called a URL.
        #"\.\s*resourceBytes\b"#,
        #"\bAsync(?:Bytes|CharacterSequence|LineSequence|UnicodeScalarSequence)\b"#,
        #"\bfor\s+try\s+await\b[^\n{]*\.\s*(?:characters|lines|unicodeScalars)\b"#,
        #"(?:\burl|URL|Url)\s*(?:\([^()\n]*\)\s*)?[?!]?\s*\.\s*lines\b"#,
    ]

    /// Foundation's `Host`, which looks up the names and the addresses of a computer.
    static let hosts = [#"\bNSHost\b"#, #"\bHost\s*(?:\.\s*current\b|\(\s*(?:name|address)\s*:)"#]

    /// SwiftUI's `Link`; and `NSWorkspace` where it opens or launches, or is held as a value, which would hide what is
    /// asked of it.
    static let links = [
        #"(?<![.\w])Link\s*(?:\(|\.\s*init\b)"#,
        #"(?<![.\w])Link\s*<[^(){}\n]*>\s*(?:\(|\.\s*init\b)"#,
        #"\bSwiftUI\s*\.\s*Link\b"#,
        #"\bNSWorkspace\b(?!\s*\.\s*(?:shared\s*\.\s*(?!open|launch|self\b)\w|(?!shared\b|open|launch|self\b)\w))"#,
    ]

    /// Foundation's `Process`. A type of ours with that name is made with arguments, and no function or other name
    /// gives it: where the type alone is read, it is taken for Foundation's.
    static let started = [
        #"\bProcess\s*\(\s*\)"#,
        #"\bProcess\s*(?:\.\s*(?:init|launchedProcess|run|self)\b|=\s*\.\s*init\b)"#,
        #"\bProcess\s*\]\s*=\s*\[\s*\.\s*init\s*\(\s*\)"#,
        #"->\s*[\[(\s]*Process\b"#,
        #"\btypealias\s+\w+\s*=\s*Process\b"#,
        #"\bclass\s+\w+\s*(?:<[^{}]*>\s*)?:\s*Process\b"#,
        #"\bFoundation\s*\.\s*Process\b"#,
    ]

    /// What finds something to call or to make by its name in a string, or gives a function of the system's a name of
    /// our own.
    static let namesInStrings = [
        beginning("dlopen"),
        beginning("dlsym"),
        beginning("NSClassFromString"),
        #"@_silgen_name\b"#,
        #"@_extern\b"#,
    ]

    /// The modules that bring in the system's calls, by which such a call can be spelled whole.
    static let withTheSystemsCalls = DependencyCheck.systemModules.sorted().joined(separator: "|")

    /// Every way a finding is written, each on its own, so that the fixture can be held to show each.
    static func patterns(of finding: Finding) -> [String] {
        patterns(of: finding) { names in names.flatMap { calling([$0]) } }
    }

    /// Every way a finding is written, with those of the system's calls as `calls` makes them of their names.
    static func patterns(of finding: Finding, calls: ([String]) -> [String]) -> [String] {
        switch finding {
        case .module: modules.map(importing)
        case .request: requests.map(beginning)
        case .socket: calls(socketCalls) + lookups.map(beginning) + hosts
        case .anyAddress: reads
        case .anotherProgram: programs.map(beginning) + calls(programCalls) + links + started
        case .byName: namesInStrings
        case .handedOn: [#"@_exported\b"#]
        }
    }

    static func importing(_ module: String) -> String {
        #"\bimport\s+(?:(?:class|enum|func|let|protocol|struct|typealias|var)\s+)?"# + module + #"\b"#
    }

    static func beginning(_ name: String) -> String {
        #"\b"# + name + #"\w*"#
    }

    /// A call of one of the system's by its bare name; its name after that of a module of the system's, called or not;
    /// and a call after any other capitalized name, which can be a module's too. A method, a declaration and a case of
    /// an enumeration with that name are ours, as `connect(_:)`, `socket(of:descriptor:)` and
    /// `case socket(SocketRecord)` are, and so is a call whose first argument has a label: a function of the system's
    /// has none. `system` is a word of ours after a type's name too (`NameMarker.system(…)`), so it is not looked for
    /// after any capitalized name.
    static func calling(_ names: [String]) -> [String] {
        func anyOf(_ names: [String]) -> String {
            "`?(?:" + names.joined(separator: "|") + ")"
        }
        let called = #"`?\s*\((?!\s*\w+\s*:)"#
        let ways = [
            #"(?<![.\w`])(?<!func\s)(?<!case\s)"# + anyOf(names) + called,
            #"\b(?:"# + withTheSystemsCalls + #")\s*\.\s*"# + anyOf(names) + #"\b"#,
        ]
        let others = names.filter { $0 != "system" }
        guard !others.isEmpty else { return ways }
        return ways + [#"(?<!case\s)(?<!case\slet\s)\b[A-Z]\w*\s*\.\s*"# + anyOf(others) + called]
    }
}

/// The proof of the rule, on its fixture and on what it says of the files it names.
extension NetworkRequestCheck {
    /// Files that hold no exception, for the fixture to be read as: others of the app and of each package that has one,
    /// the filter and the helper, and the names above in another folder or another spelling.
    static let elsewhere = [
        "App/AppDelegate.swift",
        "App/Settings/ActivityContext.swift",
        "app/activitycontext.swift",
        "Extensions/NetworkFilter/main.swift",
        "Helper/main.swift",
        "Packages/SightVitals/Sources/SightVitals/Network/NetworkSource.swift",
        "Packages/SightVitals/Sources/SightVitals/NetworkPathWatcher.swift",
        "Packages/SightVitals/Sources/SightVitals/Temperature/ReportLibrary.swift",
        "Packages/SightUI/Sources/SightUI/Settings/Notices+Bundle.swift",
        "Packages/SightUI/Sources/SightUI/Settings/SettingsParts.swift",
        "Packages/SightUpdates/Sources/SightUpdates/UpdateRequest.swift",
        "Packages/SightPresentation/Sources/SightPresentation/Updates/UpdateLibrary.swift",
    ]

    /// A line of the fixture that the rule must refuse, but in the files with an exception that it names, or that are
    /// in a folder it names.
    struct Mark {
        let number: Int
        let finding: Finding
        let butIn: [String]
    }

    /// The marks in the fixture: `// expect: module`, or `// expect: module, but in SightUpdates`.
    static func marks(in text: String) -> [Mark] {
        text.components(separatedBy: "\n").enumerated().compactMap { offset, line in
            guard let mark = line.components(separatedBy: "// expect: ").dropFirst().first else { return nil }
            let parts = mark.components(separatedBy: ", but in ")
            guard let finding = Finding(rawValue: parts[0]) else { return nil }
            return Mark(
                number: offset + 1,
                finding: finding,
                butIn: parts.dropFirst().flatMap { $0.components(separatedBy: ", ") }
            )
        }
    }

    /// Checks that the rule refuses exactly the fixture's marked lines, each for what its mark says, by which file the
    /// fixture is read as, that everything on the rule's lists stands there, and that each exception has a line there
    /// which passes in its file alone.
    static func selfTest(root: URL) -> [Violation] {
        guard let text = try? String(contentsOf: root.appending(path: fixture), encoding: .utf8) else {
            return [Violation(location: fixture, message: "could not read the fixture")]
        }
        let marks = marks(in: text)
        let code = SourceCleaner.clean(text, keepingStrings: false)
        var problems = Finding.allCases.flatMap(patterns).filter { ranges(of: $0, in: code).isEmpty }.map {
            Violation(location: fixture, message: "the fixture has no line that is written so: \($0)")
        }
        let files = exceptions.map(\.file)
        problems += (files + elsewhere).flatMap { path -> [Violation] in
            let names = Set(path.components(separatedBy: "/"))
            let excused = marks.filter { files.contains(path) && !names.isDisjoint(with: $0.butIn) }
            guard !files.contains(path) || !excused.isEmpty else {
                return [Violation(location: fixture, message: "the fixture has no line that only \(path) may hold")]
            }
            let expected = marks.filter { mark in !excused.contains { $0.number == mark.number } }
            return check(text, readAs: path, expected: expected)
        }
        problems += selfTestPlaces() + selfTestAddresses()
        if problems.isEmpty {
            print("Refused all \(marks.count) deliberate lines in \(fixture), each but where it may stand.")
        }
        return problems
    }

    /// Checks that the rule refuses exactly these lines of the fixture, read as the file at a path.
    static func check(_ text: String, readAs path: String, expected: [Mark]) -> [Violation] {
        func said(_ number: Int, _ finding: Finding) -> String {
            "\(fixture):\(number): \(finding.rawValue)"
        }
        let expected = Set(expected.map { said($0.number, $0.finding) })
        let found = Set(refused(in: text, readAs: path).map { said($0.number, $0.finding) })
        return expected.subtracting(found).sorted().map {
            Violation(location: $0, message: "read as \(path), the rule on requests over the network missed this line")
        } + found.subtracting(expected).sorted().map {
            Violation(location: $0, message: "read as \(path), the rule on requests over the network refused this line")
        }
    }

    /// Checks what the rule says of the files it names and of the addresses, on made-up ones, and which it reads.
    static func selfTestPlaces() -> [Violation] {
        let repository = #"static let repository = "https://git.example/sight""#
        func found(_ text: String?, isAwaited: Bool = false, constant: String = repository) -> Int {
            let exception = Exception(
                file: "App/Made.swift", code: ["open(page)"], reason: "made up", address: "repository",
                isAwaited: isAwaited
            )
            return placeViolations([exception]) { $0 == product ? constant : text }.count
        }
        let cases: [(what: String, holds: Bool)] = [
            ("a file that holds what is excused", found("open(page)") == 0),
            ("a file that is missing", found(nil) == 1),
            ("a file that is awaited", found(nil, isAwaited: true) == 0),
            ("a file that no longer holds it", found("open(other)") == 1),
            ("an awaited file that is there", found("open(page)", isAwaited: true) == 1),
            ("an awaited file that is there and does not hold it", found("open(other)", isAwaited: true) == 2),
            ("an address made at run time", found("open(page)", constant: "static var repository: String { a }") == 1),
            ("a package's test", !reads("Packages/SightUpdates/Tests/SightUpdatesTests/LoopbackServer.swift")),
            ("a source in a folder called Tests", reads("Packages/SightUI/Sources/SightUI/Tests/Made.swift")),
        ] + ["Made.c", "Made.M", "Made.mm", "Made.cpp", "Made.h", "module.modulemap"].map {
            ("a file it cannot read, \($0)", cannotRead("App/" + $0))
        } + ["Made.swift", "Info.plist", "Made.sql"].map {
            ("a file with nothing to read, \($0)", !cannotRead("App/" + $0))
        }
        return cases.filter { !$0.holds }.map { wrong(about: $0.what) }
    }

    static func wrong(about what: String) -> Violation {
        Violation(location: fixture, message: "the rule on requests over the network is wrong about \(what)")
    }

    /// Checks which addresses the rule takes for written out, on declarations made up for it. In each, `repository` and
    /// `page` are what the rule asks about, and one of them is what makes the declaration right or wrong.
    static func selfTestAddresses() -> [Violation] {
        let repository = #"static let repository = "https://git.example/sight""#
        let page = #"static let page = repository + "/releases/latest""#
        let both = repository + "\n" + page
        let made = "static var repository: String { made() }"
        let right: [(what: String, text: String)] = [
            ("the two as they stand", "enum Made {\n" + both + "\n}"),
            ("a whole address of its own", repository + "\n" + #"static let page = "https://git.example/newest""#),
            ("a line that breaks before the page", repository + "\nstatic let page = repository\n    + \"/releases\""),
            ("another constant after it", both + "\n\n/// Its name.\npublic static let name = \"Sight\""),
            ("an attribute after it", both + "\n@MainActor static let name = made()"),
            ("the name used elsewhere", both + "\nstatic let issues = repository + \"/issues\""),
        ]
        let wrong: [(what: String, text: String)] = [
            ("something put into the address", repository + "\n" + #"static let page = "https://\(made())""#),
            ("something added on the line", both + #" + "?from=\(made())""#),
            ("something added on the next line", both + "\n    " + #"+ "?from=\(made())""#),
            ("something added after a comment", both + "\n\n    // Where it is from.\n    + made()"),
            ("the repository's address added to", repository + "\n    + made()\n" + page),
            ("the repository's address changed", repository + "\n    .replacing(\"git\", with: made())\n" + page),
            ("another operator", both + "\n    ?? made()"),
            ("a member in an #if", both + "\n#if DEBUG\n    .appending(made())\n#endif"),
            ("a conversion that makes something of it", both + "\n    as Made"),
            ("a page after a repository's address that is not there", page),
            ("a page handed on", repository + "\nstatic let page = made(repository)"),
            ("a repository's address in another type too", both + "\nenum Other {\n" + repository + "\n}"),
            ("one in each branch of an #if", "#if A\n\(made)\n#else\n\(repository)\nlet a = 1\n#endif\n" + page),
            ("a second one in backticks", both + "\nenum Other {\nstatic let `repository` = made()\n}"),
            ("a second one in a pattern", both + "\nenum Other {\nstatic let (name, repository) = made()\n}"),
            ("a second one in a list", both + "\nenum Other {\nstatic let name = 1, repository = made()\n}"),
            ("one that only a string holds", made + "\nlet text = \"\"\"\n\(repository)\n\"\"\"\n" + page),
        ]
        return right.filter { !isWrittenOut("page", in: $0.text) }.map { Self.wrong(about: $0.what) }
            + wrong.filter { isWrittenOut("page", in: $0.text) }.map { Self.wrong(about: $0.what) }
    }
}

let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let violations = (
    ImportCheck.run(root: root) + InterfaceImportCheck.run(root: root) + FileImportCheck.run(root: root)
        + BinaryArchiveCheck.selfTest() + OutsideImportCheck.run(root: root)
        + LinkCheck.run(root: root) + RootCodeCheck.run(root: root) + ProjectCheck.run(root: root)
        + AppImportCheck.run(root: root) + TestImportCheck.run(root: root) + OutsideDependencyCheck.selfTest()
        + DemoCheck.run(root: root) + SamplingCheck.run(root: root)
        + PureModelCheck.flows.run(root: root) + PureModelCheck.policy.run(root: root) + RegistryCheck.run(root: root)
        + AnswerCheck.run(root: root) + LoginItemsCheck.run(root: root) + NetworkRequestCheck.run(root: root)
        + TestsFolderCheck.selfTest()
).sorted()
for violation in violations {
    print("\(violation.location): error: \(violation.message)")
}

if violations.isEmpty {
    print("Import rules hold.")
} else {
    print("\(violations.count) import rule violation(s). The rules are in docs/engineering/architecture.md "
        + "§3, §15.1, §16.9 (SightFlows and SightPolicy: §3), for the I/O registry in "
        + "docs/engineering/vitals/README.md rule 9, for the person's answers in docs/engineering/store.md §16, "
        + "for the login items and the person's own defaults in docs/engineering/views.md §17.1 and §17.2, and for "
        + "requests over the network in docs/engineering/security-privacy.md §5.")
    exit(1)
}
