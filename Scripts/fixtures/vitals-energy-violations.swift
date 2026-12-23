// SPDX-License-Identifier: Apache-2.0

// Deliberate mistakes for the SightVitals registry rule in Scripts/check-imports.swift (`RegistryCheck`), read as the
// one file that uses the library of energy counters (ComponentPower/ReportLibrary.swift). The check fails unless it
// refuses exactly the lines marked `expect` below. This file is never built: no target or package includes Scripts/.
// Unmarked lines must pass: the library, the look-up, the seven functions that read counters, and the key under which
// a list holds its channels.

import Darwin
import Foundation

let library = dlopen("/usr/lib/libIOReport.dylib", RTLD_NOW)
let key = "IOReportChannels"
let lookedUp = [
    dlsym(library, "IOReportCopyChannelsInGroup"),
    dlsym(library, "IOReportCreateSubscription"),
    dlsym(library, "IOReportCreateSamples"),
    dlsym(library, "IOReportChannelGetGroup"),
    dlsym(library, "IOReportChannelGetChannelName"),
    dlsym(library, "IOReportChannelGetUnitLabel"),
    dlsym(library, "IOReportSimpleGetIntegerValue"),
]

// A list of every group, or one put together from several, holds more than the energy counters.
let everything = dlsym(library, "IOReportCopyAllChannels") // expect: refused
let numbered = dlsym(library, "IOReportCopyChannelsWithID") // expect: refused
let ofDriver = dlsym(library, "IOReportCopyChannelsForDriver") // expect: refused
let merged = dlsym(library, "IOReportMergeChannels") // expect: refused
let added = dlsym(library, "IOReportAddChannelDescription") // expect: refused

// Nor may it read more of a channel than its group, its name, its unit and its counter.
let driver = dlsym(library, "IOReportChannelGetDriverName") // expect: refused
let number = dlsym(library, "IOReportChannelGetChannelID") // expect: refused
let state = dlsym(library, "IOReportStateGetResidency") // expect: refused
let walked = dlsym(library, "IOReportIterate") // expect: refused
let process = dlsym(library, "IOReportCopyCurrentProcessName") // expect: refused
let called = IOReportSampleCopyDescription(key, nil) // expect: refused

// Nor reach the HID system, the registry or a driver from here.
let client = dlsym(library, "IOHIDEventSystemClientCreate") // expect: refused
let entry = dlsym(library, "IORegistryEntryCreateCFProperties") // expect: refused
let opened = dlsym(library, "IOServiceOpen") // expect: refused
let matching = IOServiceMatching("ExampleClass") // expect: refused

@_silgen_name("IOReportCreateSamples") // expect: refused
func hidden(_ subscription: UInt32) -> Int64

/* dlsym(library, "IOReportCopyAllChannels") */

let example = "Example channel"
