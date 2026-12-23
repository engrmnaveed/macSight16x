// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation

// UNDOCUMENTED INTERFACE, allowed by docs/decisions.md #42 B for temperatures and nothing else.
//
// IOKit exports the functions named below and the SDK lists them in IOKit's stub, but no header declares them and
// Apple documents none of them. Their arguments were worked out by calling them (docs/engineering/spikes/S2-sensors.md
// §10). A macOS release can change or remove any of them, so they are looked up by name when first needed, and one that
// is missing leaves the app without temperatures and nothing worse.
//
// This is the only file that may name them or look a function up by its name. Scripts/check-imports.swift and
// `HIDEventSystemTests` hold the package to that, and this file to these six functions.

/// One service of the HID event system, to be asked for one property or one value at a time.
struct HIDService: Sendable {
    /// The text under a property's key, or `nil` when the service has no such property or it is not text. Untrusted.
    let text: @Sendable (_ property: String) -> String?
    /// One field of the service's newest event of a type, or `nil` when it has no such event.
    let value: @Sendable (_ eventType: Int64, _ field: Int32) -> Double?
}

/// Finds services of the HID event system and hands them over to be asked.
///
/// It makes the calls and nothing else. It holds no usage page, property or event type of its own: the caller names
/// them all, so a test that stands in for it sees everything a source asks for. It registers for no event, so it is
/// told of none: it can only be asked for a value.
enum HIDEventSystem {
    /// Finds the services whose properties have these values, or `nil` when the system gives no list.
    typealias Finder = @Sendable (_ matching: [String: Int]) -> [HIDService]?

    /// The services of this Mac that match. The system does not say why it gives none, so an empty list or `nil` is
    /// also what a refusal looks like.
    static func services(matching: [String: Int]) -> [HIDService]? {
        guard let functions, let client = functions.create(kCFAllocatorDefault)?.takeRetainedValue() else { return nil }
        functions.setMatching(client, matching as CFDictionary)
        guard let services = functions.copyServices(client)?.takeRetainedValue() as? [AnyObject] else { return nil }
        return services.map { service in
            let handle = Handle(functions: functions, client: client, service: service)
            return HIDService(text: handle.text, value: handle.value)
        }
    }

    /// The functions of this Mac's IOKit, looked up once. They are part of the system the app started on, so one that
    /// is missing does not turn up later.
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
        private let client: AnyObject
        private let service: AnyObject

        init(functions: HIDFunctions, client: AnyObject, service: AnyObject) {
            self.functions = functions
            self.client = client
            self.service = service
        }

        @Sendable func text(_ property: String) -> String? {
            functions.copyProperty(service, property as CFString)?.takeRetainedValue() as? String
        }

        @Sendable func value(_ eventType: Int64, _ field: Int32) -> Double? {
            guard let event = functions.copyEvent(service, eventType, nil, 0)?.takeRetainedValue() else { return nil }
            return functions.floatValue(event, field)
        }
    }
}

/// The six functions used. Those with Create or Copy in their names give an object the caller owns, so what they return
/// is taken retained and released by Swift.
struct HIDFunctions: Sendable {
    typealias Create = @convention(c) @Sendable (CFAllocator?) -> Unmanaged<CFTypeRef>?
    /// What it returns, if anything, is not known, so nothing is read from it.
    typealias SetMatching = @convention(c) @Sendable (CFTypeRef, CFDictionary) -> Void
    typealias CopyServices = @convention(c) @Sendable (CFTypeRef) -> Unmanaged<CFArray>?
    typealias CopyProperty = @convention(c) @Sendable (CFTypeRef, CFString) -> Unmanaged<CFTypeRef>?
    typealias CopyEvent = @convention(c) @Sendable (CFTypeRef, Int64, CFTypeRef?, UInt32) -> Unmanaged<CFTypeRef>?
    typealias FloatValue = @convention(c) @Sendable (CFTypeRef, Int32) -> Double

    let create: Create
    let setMatching: SetMatching
    let copyServices: CopyServices
    let copyProperty: CopyProperty
    let copyEvent: CopyEvent
    let floatValue: FloatValue

    /// Looks every function up by its name, or gives `nil` when one is missing.
    init?(symbol: (String) -> UnsafeMutableRawPointer?) {
        guard let create = symbol("IOHIDEventSystemClientCreate"),
              let setMatching = symbol("IOHIDEventSystemClientSetMatching"),
              let copyServices = symbol("IOHIDEventSystemClientCopyServices"),
              let copyProperty = symbol("IOHIDServiceClientCopyProperty"),
              let copyEvent = symbol("IOHIDServiceClientCopyEvent"),
              let floatValue = symbol("IOHIDEventGetFloatValue")
        else { return nil }
        self.create = unsafeBitCast(create, to: Create.self)
        self.setMatching = unsafeBitCast(setMatching, to: SetMatching.self)
        self.copyServices = unsafeBitCast(copyServices, to: CopyServices.self)
        self.copyProperty = unsafeBitCast(copyProperty, to: CopyProperty.self)
        self.copyEvent = unsafeBitCast(copyEvent, to: CopyEvent.self)
        self.floatValue = unsafeBitCast(floatValue, to: FloatValue.self)
    }
}
