// SPDX-License-Identifier: Apache-2.0

@testable import SightVitals
import Testing

/// Two files ask the system on behalf of others: `DeviceRegistry.swift` the I/O registry, and `HIDEventSystem.swift`
/// the HID event system, which also carries keys and pointers. No test can stand in for them and note what they ask for
/// by themselves, and a test that looks for the names of calls misses the next way to write one. So their code is
/// compared, whole, with the copy below. Comments and empty lines do not count.
///
/// A test that fails here is not mended by copying the new code over the old. Read the change first: each call must be
/// one that docs/decisions.md #42 allows, must ask for what its caller names and nothing else, and must be made in this
/// one place. Then change the copy in the same commit, so that whoever reviews it sees both.
struct PinnedCodeTests {
    @Test func `the file that calls the registry is, line for line, the one that was reviewed`() throws {
        let code = try DeviceRegistryTests.code(of: DeviceRegistryTests.sources.appending(path: "DeviceRegistry.swift"))
        #expect(code == deviceRegistryCode)
    }

    @Test func `the file that calls the HID event system is, line for line, the one that was reviewed`() throws {
        let code = try DeviceRegistryTests.code(of: HIDEventSystemTests.file)
        #expect(code == hidEventSystemCode)
    }
}

private let deviceRegistryCode = #"""
import Foundation
import IOKit
enum DeviceRegistry {
    typealias Finder = @Sendable (_ className: String) -> KeyedValues?
    static func firstEntry(ofClass className: String) -> KeyedValues? {
        guard let matching = IOServiceMatching(className) else { return nil }
        let service = IOServiceGetMatchingService(kIOMainPortDefault, matching)
        guard service != 0 else { return nil }
        let entry = Handle(service)
        return KeyedValues { key in
            IORegistryEntryCreateCFProperty(entry.service, key as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue()
        }
    }
    private final class Handle {
        let service: io_service_t
        init(_ service: io_service_t) {
            self.service = service
        }
        deinit {
            IOObjectRelease(service)
        }
    }
}
"""#

private let hidEventSystemCode = #"""
import Darwin
import Foundation
import IOKit.hidsystem
struct HIDService: Sendable {
    let conforms: @Sendable (_ usagePage: UInt32, _ usage: UInt32) -> Bool
    let text: @Sendable (_ property: String) -> String?
    let identifier: @Sendable () -> UInt64?
    let value: @Sendable (_ eventType: Int64, _ field: Int32) -> Double?
}
enum HIDEventSystem {
    typealias Finder = @Sendable (_ matching: [String: Int]) -> [HIDService]?
    static func services(matching: [String: Int]) -> [HIDService]? {
        guard let functions, let client = functions.create(kCFAllocatorDefault)?.takeRetainedValue() else { return nil }
        functions.setMatching(client, matching as CFDictionary)
        guard let services = IOHIDEventSystemClientCopyServices(client) as? [IOHIDServiceClient] else { return nil }
        return services.map { service in
            let handle = Handle(functions: functions, client: client, service: service)
            return HIDService(
                conforms: handle.conforms, text: handle.text, identifier: handle.identifier, value: handle.value
            )
        }
    }
    private static let functions: HIDFunctions? = {
        guard let library = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_NOW) else { return nil }
        return HIDFunctions { dlsym(library, $0) }
    }()
    private final class Handle: @unchecked Sendable {
        private let functions: HIDFunctions
        private let client: IOHIDEventSystemClient
        private let service: IOHIDServiceClient
        init(functions: HIDFunctions, client: IOHIDEventSystemClient, service: IOHIDServiceClient) {
            self.functions = functions
            self.client = client
            self.service = service
        }
        @Sendable func conforms(_ usagePage: UInt32, _ usage: UInt32) -> Bool {
            IOHIDServiceClientConformsTo(service, usagePage, usage) != 0
        }
        @Sendable func text(_ property: String) -> String? {
            IOHIDServiceClientCopyProperty(service, property as CFString) as? String
        }
        @Sendable func identifier() -> UInt64? {
            IOHIDServiceClientGetRegistryID(service) as? UInt64
        }
        @Sendable func value(_ eventType: Int64, _ field: Int32) -> Double? {
            guard let event = functions.copyEvent(service, eventType, nil, 0)?.takeRetainedValue() else { return nil }
            return functions.floatValue(event, field)
        }
    }
}
struct HIDFunctions: Sendable {
    typealias Create = @convention(c) @Sendable (CFAllocator?) -> Unmanaged<IOHIDEventSystemClient>?
    typealias SetMatching = @convention(c) @Sendable (IOHIDEventSystemClient, CFDictionary) -> Void
    typealias CopyEvent = @convention(c) @Sendable (IOHIDServiceClient, Int64, CFTypeRef?, UInt32)
        -> Unmanaged<CFTypeRef>?
    typealias FloatValue = @convention(c) @Sendable (CFTypeRef, Int32) -> Double
    let create: Create
    let setMatching: SetMatching
    let copyEvent: CopyEvent
    let floatValue: FloatValue
    init?(symbol: (String) -> UnsafeMutableRawPointer?) {
        guard let create = symbol("IOHIDEventSystemClientCreate"),
              let setMatching = symbol("IOHIDEventSystemClientSetMatching"),
              let copyEvent = symbol("IOHIDServiceClientCopyEvent"),
              let floatValue = symbol("IOHIDEventGetFloatValue")
        else { return nil }
        self.create = unsafeBitCast(create, to: Create.self)
        self.setMatching = unsafeBitCast(setMatching, to: SetMatching.self)
        self.copyEvent = unsafeBitCast(copyEvent, to: CopyEvent.self)
        self.floatValue = unsafeBitCast(floatValue, to: FloatValue.self)
    }
}
"""#
