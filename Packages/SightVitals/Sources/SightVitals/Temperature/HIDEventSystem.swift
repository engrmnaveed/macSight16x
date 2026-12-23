// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
import IOKit.hidsystem

// PARTLY UNDOCUMENTED INTERFACE, allowed by docs/decisions.md #42 B for temperatures and nothing else.
//
// Eight functions of IOKit are used. Four are declared and described in the SDK (IOKit/hidsystem/
// IOHIDEventSystemClient.h and IOHIDServiceClient.h) and are called as any other: the list of services, one property of
// a service, whether a service is of a kind, and its identifier in the I/O registry. The four in `HIDFunctions` are
// not: IOKit exports them and the SDK lists them in IOKit's stub, but no header declares them, and their arguments were
// worked out by calling them (docs/engineering/spikes/S2-sensors.md §10). A macOS release can change or remove any of
// the four, so they are looked up by name when first needed, and one that is missing leaves the app without
// temperatures and nothing worse.
//
// The header's own way to make a client, `…CreateSimpleClient`, was tried first: its client lists the same sensors and
// gives no temperature from any (docs/engineering/vitals/temperature.md §2).
//
// This is the only file that may name any of them or look a function up by its name. Scripts/check-imports.swift holds
// the package to that, and `PinnedCodeTests` compares the code of this file with a copy, so no change to it goes by
// unseen.

/// One service of the HID event system, to be asked for one thing at a time.
struct HIDService: Sendable {
    /// Whether the service is of the kind with this usage page and usage. It asks the service for nothing else.
    let conforms: @Sendable (_ usagePage: UInt32, _ usage: UInt32) -> Bool
    /// The text under a property's key, or `nil` when the service has no such property or it is not text. Untrusted.
    let text: @Sendable (_ property: String) -> String?
    /// The identifier of the service's entry in the I/O registry, or `nil` when it gives none. It is the same for every
    /// process and in every list, and holds only until the Mac restarts (`IOKit/IOKitLib.h`), so it does not identify
    /// the Mac.
    let identifier: @Sendable () -> UInt64?
    /// One field of the service's newest event of a type, or `nil` when it has no such event.
    let value: @Sendable (_ eventType: Int64, _ field: Int32) -> Double?
}

/// Finds services of the HID event system and hands them over to be asked.
///
/// It makes the calls and nothing else. It holds no usage page, property or event type of its own: the caller names
/// them all, so a test that stands in for it sees everything a source asks for. It registers for no event, so it is
/// told of none: it can only be asked for a value.
enum HIDEventSystem {
    /// Finds the services whose properties have these values, or `nil` when the system gives no list. That the list
    /// holds nothing else is not certain, since the function that sets the match says nothing of whether it did: the
    /// caller checks what kind each service is before it asks it for anything.
    typealias Finder = @Sendable (_ matching: [String: Int]) -> [HIDService]?

    /// The services of this Mac that match. The system does not say why it gives none, so an empty list or `nil` is
    /// also what a refusal looks like.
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

    /// The undocumented functions of this Mac's IOKit, looked up once. They are part of the system the app started on,
    /// so one that is missing does not turn up later.
    private static let functions: HIDFunctions? = {
        guard let library = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_NOW) else { return nil }
        return HIDFunctions { dlsym(library, $0) }
    }()

    /// Holds a service, and the client it was listed by, for as long as it can be asked.
    ///
    /// Unchecked because the system's objects are not marked `Sendable`. Both are set once. The functions are called
    /// on them by one thread at a time, since a source makes every call on its one `OffPoolReader`; anywhere else they
    /// are only kept and released, which Core Foundation allows on any thread.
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

/// The four functions no header declares. Those with Create or Copy in their names give an object the caller owns, so
/// what they return is taken retained and released by Swift.
struct HIDFunctions: Sendable {
    typealias Create = @convention(c) @Sendable (CFAllocator?) -> Unmanaged<IOHIDEventSystemClient>?
    /// What it returns, if anything, is not known, so nothing is read from it.
    typealias SetMatching = @convention(c) @Sendable (IOHIDEventSystemClient, CFDictionary) -> Void
    typealias CopyEvent = @convention(c) @Sendable (IOHIDServiceClient, Int64, CFTypeRef?, UInt32)
        -> Unmanaged<CFTypeRef>?
    typealias FloatValue = @convention(c) @Sendable (CFTypeRef, Int32) -> Double

    let create: Create
    let setMatching: SetMatching
    let copyEvent: CopyEvent
    let floatValue: FloatValue

    /// Looks every function up by its name, or gives `nil` when one is missing.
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
