// SPDX-License-Identifier: Apache-2.0

// Deliberate mistakes for the SightVitals registry rule in Scripts/check-imports.swift (`RegistryCheck`), read as any
// file of the package but the five that have calls of their own. The check fails unless it refuses exactly the lines
// marked `expect` below. This file is never built: no target or package includes Scripts/. Unmarked lines must pass:
// the power sources interface, constants, types, and calls only in comments or strings.

import Foundation
import IOKit
import IOKit.ps

// The documented interface for batteries and power supplies.
let sources = IOPSCopyPowerSourcesInfo()?.takeRetainedValue()
let list = IOPSCopyPowerSourcesList(sources)?.takeRetainedValue()

// Even the calls DeviceRegistry.swift makes are refused here.
let matching = IOServiceMatching("ExampleClass") // expect: refused
let service = IOServiceGetMatchingService(kIOMainPortDefault, matching) // expect: refused
let one = IORegistryEntryCreateCFProperty(service, "Example" as CFString, nil, 0) // expect: refused
let released = IOObjectRelease(service) // expect: refused

// Nor may a file reach an entry another way: by its path, by its name, or through the tree.
let path = IORegistryEntryFromPath(kIOMainPortDefault, "IOService:/Example") // expect: refused
let named = IOServiceNameMatching("example") // expect: refused
let disk = IOBSDNameMatching(kIOMainPortDefault, 0, "disk0") // expect: refused
let root = IORegistryGetRootEntry(kIOMainPortDefault) // expect: refused

// Nor with the call under a module's name, taken as a value, or split over two lines.
let whole = IOKit.IORegistryEntryCreateCFProperties(service, nil, nil, 0) // expect: refused
let copy = IORegistryEntryCreateCFProperties // expect: refused
let split = IOKit
    .IORegistryEntrySearchCFProperty(service, kIOServicePlane, "Example" as CFString, nil, 0) // expect: refused

// Nor through another interface that reads an entry whole, or by a name only the running program sees.
let battery = IOPMCopyBatteryInfo(kIOMainPortDefault, nil) // expect: refused
let symbol = dlsym(nil, "IORegistryEntryCreateCFProperties") // expect: refused
let library = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY) // expect: refused
@_silgen_name("IORegistryEntryCreateCFProperties") // expect: refused
func hidden(_ entry: UInt32) -> Int32

// Nor may it connect to a driver: only SMCConnection.swift may, for the fans.
var connection: io_connect_t = 0
let opened = IOServiceOpen(service, mach_task_self_, 0, &connection) // expect: refused
let sent = IOConnectCallStructMethod(connection, 2, nil, 0, nil, nil) // expect: refused

// Nor may it name the HID system, in code or in a string: only HIDEventSystem.swift may, for temperatures.
let client = IOHIDEventSystemClientCreate(kCFAllocatorDefault) // expect: refused
let manager = IOHIDManagerCreate(kCFAllocatorDefault, 0) // expect: refused
let name = "IOHIDEventSystemClientCopyServices" // expect: refused

// Nor the library of energy counters: only ReportLibrary.swift may, for the power of components.
let samples = IOReportCreateSamples(client, nil, nil) // expect: refused
let channels = "IOReportCopyChannelsInGroup" // expect: refused

// IOServiceMatching("ExampleClass")
/* IORegistryEntryCreateCFProperties(service, nil, nil, 0) */
let text = "IOServiceMatching"
let interpolated = "found \(IOServiceMatching("ExampleClass") as Any)" // expect: refused
let port = kIOMainPortDefault
let plane = kIOServicePlane
let entry: io_registry_entry_t = 0
let diskIOService = "a name of our own"
