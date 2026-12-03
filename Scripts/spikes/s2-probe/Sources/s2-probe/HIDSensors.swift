// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation

// UNDOCUMENTED INTERFACE. MEASUREMENT ONLY.
//
// The HID event system client functions used here (IOHIDEventSystemClientCreate,
// IOHIDEventSystemClientSetMatching, IOHIDEventSystemClientCopyServices,
// IOHIDServiceClientCopyProperty, IOHIDServiceClientCopyEvent, IOHIDEventGetFloatValue) are
// exported by IOKit and listed in the SDK's IOKit.tbd, but the macOS SDK ships no header for
// them and Apple documents none of them. The argument lists were confirmed here only by calling
// them. Apple can change or close any of it in an update.
//
// The usage pages and usages that select sensors (0xff00/5 for temperature, 0xff08/2 and
// 0xff08/3 for current and voltage) are vendor-defined values seen with `hidutil list` on this
// Mac. The event type numbers (15 temperature, 25 power) and the field encoding (type << 16)
// are likewise not in any public header. Nothing here may go into the product unless the
// project owner agrees to adopt an undocumented interface.

private enum HIDFunctions {
    typealias ClientCreate = @convention(c) (CFAllocator?) -> OpaquePointer?
    typealias ClientSetMatching = @convention(c) (OpaquePointer, CFDictionary) -> Int32
    typealias ClientCopyServices = @convention(c) (OpaquePointer) -> Unmanaged<CFArray>?
    typealias ServiceCopyProperty = @convention(c) (OpaquePointer, CFString) -> Unmanaged<CFTypeRef>?
    typealias ServiceCopyEvent = @convention(c) (OpaquePointer, Int64, OpaquePointer?, UInt32) -> OpaquePointer?
    typealias EventGetFloatValue = @convention(c) (OpaquePointer, Int32) -> Double

    struct Table {
        let create: ClientCreate
        let setMatching: ClientSetMatching
        let copyServices: ClientCopyServices
        let copyProperty: ServiceCopyProperty
        let copyEvent: ServiceCopyEvent
        let floatValue: EventGetFloatValue
    }

    static func load() -> Table? {
        guard let handle = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_NOW) else { return nil }
        func symbol<T>(_ name: String, _ type: T.Type) -> T? {
            guard let address = dlsym(handle, name) else { return nil }
            return unsafeBitCast(address, to: type)
        }
        guard let create = symbol("IOHIDEventSystemClientCreate", ClientCreate.self),
              let setMatching = symbol("IOHIDEventSystemClientSetMatching", ClientSetMatching.self),
              let copyServices = symbol("IOHIDEventSystemClientCopyServices", ClientCopyServices.self),
              let copyProperty = symbol("IOHIDServiceClientCopyProperty", ServiceCopyProperty.self),
              let copyEvent = symbol("IOHIDServiceClientCopyEvent", ServiceCopyEvent.self),
              let floatValue = symbol("IOHIDEventGetFloatValue", EventGetFloatValue.self)
        else { return nil }
        return Table(
            create: create, setMatching: setMatching, copyServices: copyServices,
            copyProperty: copyProperty, copyEvent: copyEvent, floatValue: floatValue
        )
    }
}

/// Temperature, current and voltage sensors published as HID event services.
final class HIDSensorSource: SensorSource {
    enum Kind {
        /// Usage page 0xff00, usage 5; event type 15 (temperature).
        case temperature
        /// Usage page 0xff08, usage 2 (current) and 3 (voltage); event type 25 (power).
        case electrical
    }

    private struct Service {
        let reference: OpaquePointer
        let name: String
        let category: Category
    }

    let kind: Kind
    /// Keep only temperature sensors whose names say which part they measure, as seen on the
    /// Mac this spike was run on: the small set a product would read.
    let namedOnly: Bool
    let documentation = Documentation.undocumented
    let costNote = "one kernel call per sensor, billed to the probe"
    private var functions: HIDFunctions.Table?
    private var client: OpaquePointer?
    /// Keeps the service references alive.
    private var serviceArray: CFArray?
    private var services: [Service] = []
    private(set) var servicesWithoutValue = 0

    /// Name prefixes kept with `namedOnly`: CPU die, battery, SSD.
    private static let namedPrefixes = ["PMU tdie", "gas gauge battery", "NAND"]

    init(kind: Kind, namedOnly: Bool = false) {
        self.kind = kind
        self.namedOnly = namedOnly && kind == .temperature
    }

    var id: String {
        switch kind {
        case .temperature: namedOnly ? "hid-temperature-named" : "hid-temperature"
        case .electrical: "hid-electrical"
        }
    }

    var interface: String {
        switch kind {
        case .temperature:
            "IOHIDEventSystemClient, usage page 0xff00 usage 5, event type 15"
                + (namedOnly ? "; names starting PMU tdie, gas gauge battery, NAND" : "")
        case .electrical: "IOHIDEventSystemClient, usage page 0xff08 usages 2 and 3, event type 25"
        }
    }

    private var eventType: Int64 { kind == .temperature ? 15 : 25 }

    func open() -> String? {
        guard let table = HIDFunctions.load() else { return "symbols not found" }
        functions = table
        guard let client = table.create(kCFAllocatorDefault) else { return "IOHIDEventSystemClientCreate returned nothing" }
        self.client = client
        let matching: [String: Any] = switch kind {
        case .temperature: ["PrimaryUsagePage": 0xFF00, "PrimaryUsage": 5]
        case .electrical: ["PrimaryUsagePage": 0xFF08]
        }
        _ = table.setMatching(client, matching as CFDictionary)
        guard let array = table.copyServices(client)?.takeRetainedValue() else { return "no services" }
        serviceArray = array
        for index in 0 ..< CFArrayGetCount(array) {
            guard let raw = CFArrayGetValueAtIndex(array, index) else { continue }
            let reference = OpaquePointer(raw)
            let name = (table.copyProperty(reference, "Product" as CFString)?.takeRetainedValue() as? String)
                .map { sanitized($0) } ?? "unnamed"
            let usage = table.copyProperty(reference, "PrimaryUsage" as CFString)?.takeRetainedValue() as? NSNumber
            if namedOnly, !Self.namedPrefixes.contains(where: { name.hasPrefix($0) }) { continue }
            let category: Category
            switch kind {
            case .temperature:
                category = .temperature
            case .electrical:
                switch usage?.intValue {
                case 2: category = .current
                case 3: category = .voltage
                default: continue
                }
            }
            services.append(Service(reference: reference, name: name, category: category))
        }
        return services.isEmpty ? "matching found no services" : nil
    }

    func sample() -> [Reading] {
        guard let functions else { return [] }
        var readings: [Reading] = []
        var missing = 0
        let field = Int32(truncatingIfNeeded: eventType << 16)
        for service in services {
            guard let event = functions.copyEvent(service.reference, eventType, nil, 0) else {
                missing += 1
                continue
            }
            let value = functions.floatValue(event, field)
            Unmanaged<AnyObject>.fromOpaque(UnsafeRawPointer(event)).release()
            let unit = switch service.category {
            case .temperature: "C"
            case .current: "A"
            case .voltage: "V"
            default: ""
            }
            readings.append(Reading(category: service.category, name: service.name, value: value, unit: unit))
        }
        servicesWithoutValue = missing
        return readings
    }
}
