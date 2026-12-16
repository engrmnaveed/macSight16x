// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import S1Shared
import Testing

/// A report holds numbers, Booleans and fixed cases only. These tests fail if a field of any other kind, text above
/// all, is added to anything a report holds, and if the JSON a report is written as holds any text but a case name.
struct ReportSchemaTests {
    /// The names of every fixed enumeration a report may hold. Adding an enumeration to the schema means adding it
    /// here; until then the JSON test fails on its names.
    static let caseNames: Set<String> = Set(
        [
            Scenario.allCases.map(\.rawValue),
            HostEventKind.allCases.map(\.rawValue),
            ErrorDomainKind.allCases.map(\.rawValue),
            SettingsOutcome.allCases.map(\.rawValue),
            PeerCheck.allCases.map(\.rawValue),
            ProbeLocation.allCases.map(\.rawValue),
            PathBucket.allCases.map(\.rawValue),
            Direction.allCases.map(\.rawValue),
            Family.allCases.map(\.rawValue),
            Transport.allCases.map(\.rawValue),
            AddressClass.allCases.map(\.rawValue),
            PortClass.allCases.map(\.rawValue),
            HostnameShape.allCases.map(\.rawValue),
            NameLength.allCases.map(\.rawValue),
            LabName.allCases.map(\.rawValue),
            ShortName.allCases.map(\.rawValue),
            DataMode.allCases.map(\.rawValue),
            DataScope.allCases.map(\.rawValue),
        ].joined()
    )

    @Test func `every field of a filter snapshot is a number, a Boolean, a fixed case or such a record`() {
        let problems = SchemaWalker.problems(in: Samples.snapshot, named: "FilterSnapshot")
        #expect(problems.isEmpty, "\(problems)")
    }

    @Test func `every field of a host report is a number, a Boolean, a fixed case or such a record`() {
        let problems = SchemaWalker.problems(in: Samples.hostReport, named: "HostReport")
        #expect(problems.isEmpty, "\(problems)")
    }

    @Test func `a snapshot filled from a working filter state passes the same walk`() {
        var state = FilterState(tableBits: 8, batchCapacity: 64)
        state.recordNewFlow(Samples.flow(port: .lab), began: uptimeNanoseconds(), watched: .both(.kib256))
        let mode = ModeInForce(mode: .both256KiB, scope: .labPort)
        _ = state.recordData(.inbound, key: Samples.flow().key, shown: 40, mode: mode, began: uptimeNanoseconds())
        var modes = ModeState()
        let set = modes.set(.both256KiB, scope: .labPort, now: 1000)
        var identification = IdentificationState(batchCapacity: 64, cacheCapacity: 8)
        // A program of the chrome bucket, so that the walk sees a name in its place.
        identification.learnForTest(
            TokenFacts(pid: 7, pidVersion: 1), PathClass(bucket: .chrome), program: ProgramNamesTests.name("Helper")
        )
        swap(&state.batch, &identification.spare)
        identification.identifySpare()
        var snapshot = Samples.snapshot
        snapshot.fill(from: HotCounts(state))
        snapshot.fill(from: identification)
        snapshot.fill(from: modes, now: 2000)
        #expect(snapshot.labFlows.count == 1)
        #expect(snapshot.chromePrograms.named.count == 1)
        #expect(set)
        #expect(snapshot.dataMode == .both256KiB)
        #expect(snapshot.dataModeMsLeft == (ModeState.lifetimeNs - 1000) / 1_000_000)
        #expect(snapshot.data.inboundBytesByPort.lab == 40)
        #expect(snapshot.dataInboundBytesByBucket.count == PathBucket.allCases.count + 1)
        let problems = SchemaWalker.problems(in: snapshot, named: "FilterSnapshot")
        #expect(problems.isEmpty, "\(problems)")
    }

    @Test func `what a snapshot copies under the state lock holds no reference, so the copy allocates nothing`() {
        // A type with no reference in it (no array, no class, no string) is copied as its bytes: copying it out under
        // the lock takes no reference count and builds nothing, and the arrays are built after the lock is let go.
        #expect(_isPOD(HotCounts.self))
        // As a control, the report itself holds arrays, and the same test tells it.
        #expect(!_isPOD(FilterSnapshot.self))
        var state = FilterState(tableBits: 8, batchCapacity: 8)
        state.recordNewFlow(Samples.flow(port: .lab), began: uptimeNanoseconds(), watched: .outbound(.kib16))
        let mode = ModeInForce(mode: .outbound16KiB, scope: .labPort)
        _ = state.recordData(.outbound, key: Samples.flow().key, shown: 12, mode: mode, began: uptimeNanoseconds())
        var snapshot = FilterSnapshot()
        snapshot.fill(from: HotCounts(state))
        #expect(snapshot.flows == state.flows)
        #expect(snapshot.data == state.data)
        #expect(snapshot.dataCallbacks == 1)
        #expect(snapshot.newFlowNs == state.newFlowNs.record)
        #expect(snapshot.dataCallbackNs == state.dataCallbackNs.record)
        #expect(snapshot.dataOutboundBytesByBucket == state.dataOutboundByBucket.record)
        #expect(snapshot.table == state.tableStats)
    }

    @Test func `no number read from a process reaches a report: no pid, pid version or start`() throws {
        // Numbers no count, clock or histogram here comes near, so that any of them in the report was copied there.
        let app = TokenFacts(pid: 1_879_048_201, pidVersion: 1_610_612_741)
        let process = TokenFacts(pid: 1_946_157_067, pidVersion: 1_543_503_877)
        let gone = TokenFacts(pid: 1_073_741_827, pidVersion: 1_207_959_559)
        let start = ProcessStart(seconds: 1_765_432_109, microseconds: 987_651)
        let reader = FakeReader()
        for pid in [app.pid, process.pid, gone.pid] {
            reader.starts[pid] = .read(start)
        }
        reader.paths[app.pid] = .bucket(.curl)
        reader.paths[process.pid] = .classified(PathClass(
            bucket: .otherApple, shapes: PathShapes(underSystem: true, cryptexes: true, webKitProcessName: true)
        ))
        reader.paths[gone.pid] = .failed(errno: ESRCH)
        let harness = Harness()
        let both = Samples.flow(app: .present(app), process: .present(process))
        _ = harness.handle(both, began: 1000)
        harness.readQueued(reader)
        _ = harness.handle(Samples.flow(key: FlowKey(high: 7, low: 7), app: .present(app)))
        _ = harness.handle(Samples.flow(key: FlowKey(high: 8, low: 8), app: .present(gone), process: .present(gone)))
        harness.pass(reader)
        var snapshot = Samples.snapshot
        snapshot.fill(from: harness.state.withLock { HotCounts($0) })
        harness.identification.withLock { snapshot.fill(from: $0) }
        let object = try JSONSerialization.jsonObject(with: JSONEncoder().encode(snapshot))
        let numbers = SchemaWalker.numbers(in: object)
        let observed: Set<Int64> = [
            Int64(app.pid), Int64(app.pidVersion), Int64(process.pid), Int64(process.pidVersion), Int64(gone.pid),
            Int64(gone.pidVersion), Int64(start.seconds), Int64(start.microseconds),
        ]
        #expect(numbers.count > 20)
        #expect(numbers.isDisjoint(with: observed), "\(numbers.intersection(observed).sorted())")
        // The run did what it should, so the numbers had every chance to get in.
        #expect(snapshot.queuedRead.byName.reduce(0) { $0 + $1.identified } == 2)
        #expect(snapshot.buckets[PathBucket.curl.index].flows == 2)
        #expect(snapshot.buckets[PathBucket.notIdentified.index].flows == 1)
        #expect(snapshot.flowTime.hits == 1)
    }

    @Test func `the walk catches a text field, a date, raw bytes and a dictionary`() {
        struct Leaky: ReportRecord {
            var count = 1
            var host = "example.com"
            var when = Date(timeIntervalSince1970: 0)
            var bytes = Data([1])
            var byName = ["a": 1]
        }
        let problems = SchemaWalker.problems(in: Leaky(), named: "Leaky")
        #expect(problems.count == 4, "\(problems)")
        #expect(problems.contains { $0.hasPrefix("Leaky.host ") })
    }

    @Test func `the walk catches a struct that conforms to ReportEnum and carries text`() {
        // Not an enumeration: it carries any text it is given, set here to a name that is a case in another type.
        struct TextTag: ReportEnum {
            var rawValue: String
            init?(rawValue: String) {
                self.rawValue = rawValue
            }

            init(text: String) {
                rawValue = text
            }

            static let allCases = [TextTag(text: "safari")]
        }
        struct Tagged: ReportRecord {
            var count = 1
            var tag = TextTag(text: "safari")
        }
        let problems = SchemaWalker.problems(in: Tagged(), named: "Tagged")
        #expect(problems.count == 1, "\(problems)")
        #expect(problems.contains { $0.hasPrefix("Tagged.tag ") })
        // The same walk accepts a real enumeration in the same place.
        struct Tagged2: ReportRecord {
            var scenario = Scenario.safari
        }
        #expect(SchemaWalker.problems(in: Tagged2(), named: "Tagged2").isEmpty)
    }

    @Test func `the walk catches an enumeration with a case that carries text`() {
        // A real enumeration, which a check of the kind of type passes, with one case that holds any text it is given.
        enum Carrying: ReportEnum {
            case plain
            case named(String)

            var rawValue: String {
                switch self {
                case .plain: "plain"
                case let .named(text): text
                }
            }

            init?(rawValue: String) {
                self = rawValue == "plain" ? .plain : .named(rawValue)
            }

            static let allCases = [Carrying.plain, .named("safari")]
        }
        struct Carried: ReportRecord {
            var count = 1
            var tag = Carrying.named("safari")
        }
        struct CarriedLater: ReportRecord {
            var count = 1
            /// The sample holds the case with no text; the enumeration has another that does.
            var tag = Carrying.plain
        }
        // The same, but its list of cases leaves out the one that holds text, and the sample holds it.
        enum Omitting: ReportEnum {
            case plain
            case named(String)

            var rawValue: String {
                switch self {
                case .plain: "plain"
                case let .named(text): text
                }
            }

            init?(rawValue: String) {
                self = rawValue == "plain" ? .plain : .named(rawValue)
            }

            static let allCases = [Omitting.plain]
        }
        struct Omitted: ReportRecord {
            var count = 1
            var tag = Omitting.named("safari")
        }
        let carried = SchemaWalker.problems(in: Carried(), named: "Carried")
        #expect(carried.count == 1, "\(carried)")
        #expect(carried.contains { $0.hasPrefix("Carried.tag ") })
        let later = SchemaWalker.problems(in: CarriedLater(), named: "CarriedLater")
        #expect(later.count == 1, "\(later)")
        #expect(later.contains { $0.hasPrefix("CarriedLater.tag ") })
        let omitted = SchemaWalker.problems(in: Omitted(), named: "Omitted")
        #expect(omitted.count == 1, "\(omitted)")
        #expect(omitted.contains { $0.hasPrefix("Omitted.tag ") })
    }

    @Test func `the JSON of a report holds no text but case names, and the program names in their one place`() throws {
        let reports = try [
            ("HostReport", JSONEncoder().encode(Samples.hostReport)),
            ("FilterSnapshot", JSONEncoder().encode(Samples.snapshot)),
        ]
        for (root, data) in reports {
            let object = try JSONSerialization.jsonObject(with: data)
            let texts = SchemaWalker.texts(in: object, at: root)
            #expect(!texts.isEmpty)
            let observed = texts.filter { SchemaWalker.isObservedNamePlace($0.path) }
            #expect(!observed.isEmpty)
            for (path, text) in observed {
                #expect(SchemaWalker.withinLimits(text), "\(path): \(text)")
            }
            let unknown = Set(texts.filter { !SchemaWalker.isObservedNamePlace($0.path) }.map(\.text))
                .subtracting(Self.caseNames)
            #expect(unknown.isEmpty, "\(unknown.sorted())")
        }
    }

    @Test func `a report reads back as it was written`() throws {
        let report = Samples.hostReport
        let decoded = try JSONDecoder().decode(HostReport.self, from: JSONEncoder().encode(report))
        #expect(decoded == report)
    }
}

/// Walks a value by reflection and lists every field that is not a number, a Boolean, a fixed case or a record of
/// those. Every optional in the value walked must be set and every array non-empty, so that nothing escapes the walk.
/// The one text allowed is an `ObservedName` in its one place, a program name of the `chrome` bucket at a snapshot's
/// top level (`FilterSnapshot.chromePrograms.named[n].name`, or the same in a host report's `snapshots[n]`), within
/// its limits; anywhere else, a look-alike nested deeper included, it is a problem.
enum SchemaWalker {
    static func problems(in value: Any, named name: String) -> [String] {
        var found: [String] = []
        walk(value, path: name, into: &found)
        return found
    }

    /// Whether a path, as the walk or `texts(in:at:)` writes it from a root named `FilterSnapshot` or `HostReport`, is
    /// the one place observed text may stand.
    static func isObservedNamePlace(_ path: String) -> Bool {
        let place = #"^(?:FilterSnapshot|HostReport\.snapshots\[\d+\])\.chromePrograms\.named\[\d+\]\.name$"#
        return path.range(of: place, options: .regularExpression) != nil
    }

    /// Whether a text is within the limits of an observed name: at most 32 bytes, each from the fixed set.
    static func withinLimits(_ text: String) -> Bool {
        text.utf8.count <= ObservedName.capacity && text.utf8.allSatisfy(ObservedName.allowed)
    }

    /// For text, the problems with it: any text is one, but an observed name in its place and within its limits. `nil`
    /// for a value that is not text.
    private static func textProblems(_ value: Any, at path: String) -> [String]? {
        if value is String || value is Substring || value is Character {
            return ["\(path) is text"]
        }
        guard let name = value as? ObservedName else {
            return nil
        }
        guard isObservedNamePlace(path) else {
            return ["\(path) is observed text outside its one place"]
        }
        return withinLimits(name.text) ? [] : ["\(path) is observed text beyond its limits"]
    }

    /// Whether a value is a leaf a report may hold (a number, a Boolean, a fixed case), and nothing to walk into. A
    /// fixed case is a case of a real enumeration with no payload on any of its cases: a struct that conforms to
    /// `ReportEnum` can carry any text, and so can a case of an enumeration that has an associated value.
    private static func isAllowedLeaf(_ value: Any) -> Bool {
        if value is Bool || value is Int || value is Int32 || value is Int64 || value is UInt32 || value is UInt64 {
            return true
        }
        guard let fixed = value as? any ReportEnum else {
            return false
        }
        return carriesNothing(fixed)
    }

    /// Whether a value and every case of its type are cases of an enumeration that carry nothing.
    private static func carriesNothing<E: ReportEnum>(_ value: E) -> Bool {
        func plainCase(_ value: Any) -> Bool {
            let mirror = Mirror(reflecting: value)
            return mirror.displayStyle == .enum && mirror.children.isEmpty
        }
        return plainCase(value) && E.allCases.allSatisfy { plainCase($0) }
    }

    private static func walk(_ value: Any, path: String, into found: inout [String]) {
        if isAllowedLeaf(value) {
            return
        }
        if let problems = textProblems(value, at: path) {
            found += problems
            return
        }
        let mirror = Mirror(reflecting: value)
        switch mirror.displayStyle {
        case .optional:
            guard let child = mirror.children.first else {
                found.append("\(path) is nil in the sample: set it, so the walk can see inside")
                return
            }
            walk(child.value, path: path, into: &found)
        case .collection:
            if mirror.children.isEmpty {
                found.append("\(path) is empty in the sample: fill it, so the walk can see inside")
            }
            for (index, child) in mirror.children.enumerated() {
                walk(child.value, path: "\(path)[\(index)]", into: &found)
            }
        case .struct where value is any ReportRecord:
            for child in mirror.children {
                walk(child.value, path: path + "." + (child.label ?? "?"), into: &found)
            }
        default:
            found.append("\(path) is a \(type(of: value)), which a report may not hold")
        }
    }

    /// Every number in a decoded JSON object, Booleans included, as whole numbers.
    static func numbers(in object: Any) -> Set<Int64> {
        switch object {
        case let number as NSNumber:
            [number.int64Value]
        case let array as [Any]:
            array.reduce(into: Set<Int64>()) { $0.formUnion(numbers(in: $1)) }
        case let dictionary as [String: Any]:
            dictionary.values.reduce(into: Set<Int64>()) { $0.formUnion(numbers(in: $1)) }
        default:
            []
        }
    }

    /// Every string value in a decoded JSON object, keys excluded, with its path written as the walk writes one.
    static func texts(in object: Any, at path: String) -> [(path: String, text: String)] {
        switch object {
        case let text as String:
            [(path, text)]
        case let array as [Any]:
            array.enumerated().flatMap { texts(in: $1, at: "\(path)[\($0)]") }
        case let dictionary as [String: Any]:
            dictionary.flatMap { texts(in: $1, at: path + "." + $0) }
        default:
            []
        }
    }
}
