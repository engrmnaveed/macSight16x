// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
@testable import SightVitals
import Synchronization
import Testing

/// The test that notes everything the temperature source asks for stands in for `HIDEventSystem`. So it cannot see what
/// that file asks for by itself, or a source that goes around it. The tests here read the code for both, and
/// `PinnedCodeTests` compares the file whole.
///
/// No ordinary test opens the HID event system: whether macOS asks the person anything when a process does so without a
/// terminal's permissions is not known (docs/engineering/vitals/temperature.md §7). The measurement test does, when
/// asked for.
struct HIDEventSystemTests {
    static let file = DeviceRegistryTests.sources.appending(path: "Temperature/HIDEventSystem.swift")

    /// The functions no header declares.
    static let lookedUp = [
        "IOHIDEventSystemClientCreate", "IOHIDEventSystemClientSetMatching", "IOHIDServiceClientCopyEvent",
        "IOHIDEventGetFloatValue",
    ]

    /// Looks the names up in this Mac's IOKit, which calls none of them.
    @Test func `four functions are looked up, and one that is missing leaves none`() throws {
        let library = try #require(dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_NOW))
        let asked = Mutex<[String]>([])
        let all = HIDFunctions { name in
            asked.withLock { $0.append(name) }
            return dlsym(library, name)
        }
        // A macOS release may take one away. Until then all four are there.
        #expect(all != nil)
        #expect(asked.withLock { $0 } == Self.lookedUp)
        for missing in Self.lookedUp {
            let functions = HIDFunctions { $0 == missing ? nil : dlsym(library, $0) }
            #expect(functions == nil)
        }
    }

    @Test func `the file that makes the calls uses eight functions, and names no page, property or event`() throws {
        let code = try DeviceRegistryTests.code(of: Self.file)
        // Every text in it is the library or a function.
        #expect(code.matches(of: /"([^"]*)"/).map { String($0.output.1) }
            == ["/System/Library/Frameworks/IOKit.framework/IOKit"] + Self.lookedUp)
        // The only number in it is the zero that stands for no options and for no, and it names no constant of the
        // system's but one.
        #expect(Set(DeviceRegistryTests.names(/\b(\d\w*)/, in: code)) == ["0"])
        #expect(Set(DeviceRegistryTests.names(/\b(k[A-Z]\w+)/, in: code)) == ["kCFAllocatorDefault"])
        // One library is opened, and nothing asks the system to be told of events.
        #expect(DeviceRegistryTests.names(/\b(dlopen|dlsym)\b/, in: code) == ["dlopen", "dlsym"])
        #expect(!code.contains(/Register|Schedule|Activate|Callback|SetProperty/))
        // Each function is called in one place, with what the caller gave. A second call could ask for more.
        #expect(DeviceRegistryTests.names(/\bfunctions\??\.(\w+(?:\([^)]*\))?)/, in: code) == [
            "create(kCFAllocatorDefault)",
            "setMatching(client, matching as CFDictionary)",
            "copyEvent(service, eventType, nil, 0)",
            "floatValue(event, field)",
        ])
        #expect(DeviceRegistryTests.names(/\b(IOHID\w+\([^)]*\))/, in: code) == [
            "IOHIDEventSystemClientCopyServices(client)",
            "IOHIDServiceClientConformsTo(service, usagePage, usage)",
            "IOHIDServiceClientCopyProperty(service, property as CFString)",
            "IOHIDServiceClientGetRegistryID(service)",
        ])
    }

    /// A source that asks `HIDEventSystem` itself goes around the finder a test gives it, and the test does not see
    /// what it asks for. So this Mac's sensors are handed to the temperature source, as they are, and to nothing else.
    @Test func `one source is handed the HID event system as it is, and no code asks it for anything itself`() throws {
        let uses = try DeviceRegistryTests.lines { line in
            let code = line.replacing("HIDEventSystem.Finder", with: "")
            return !DeviceRegistryTests.names(/\b(HIDEventSystem|HIDFunctions)\b/, in: code).isEmpty
        }
        #expect(uses.filter { $0.key != "HIDEventSystem.swift" } == [
            "TemperatureSource.swift": [
                "self.init(find: { HIDEventSystem.services(matching: $0) }, pause: .milliseconds(250))",
            ],
        ])
    }

    @Test func `no other file names the HID event system's functions`() throws {
        let callers = try DeviceRegistryTests.lines { !DeviceRegistryTests.names(/(IOHID)/, in: $0).isEmpty }
        #expect(Set(callers.keys) == ["HIDEventSystem.swift"])
    }

    /// The other one is the file that uses the library of energy counters (`ReportLibraryTests`).
    @Test func `two files load functions by name, and no other does`() throws {
        let callers = try DeviceRegistryTests.lines { line in
            let loads = /(\bdl(?:sym|open|vsym|func)\b|@_silgen_name|@_extern)/
            return !DeviceRegistryTests.names(loads, in: line).isEmpty
        }
        #expect(Set(callers.keys) == ["HIDEventSystem.swift", "ReportLibrary.swift"])
    }
}
