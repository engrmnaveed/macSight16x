// SPDX-License-Identifier: Apache-2.0

import CoreAudio
import Darwin
import Foundation

/// `audio`: which processes have audio input or output running, from CoreAudio's process
/// objects (documented in <CoreAudio/AudioHardware.h>, macOS 14.2 and later).
///
/// Reads state only. Opens no device and records nothing.
enum AudioCommand {
    static func run(_ options: Options) {
        Out.section("Audio clients (kAudioHardwarePropertyProcessObjectList)")
        let system = AudioObjectID(kAudioObjectSystemObject)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyProcessObjectList,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        var status = AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size)
        guard status == noErr else {
            Out.row("list of process objects", "refused, OSStatus \(status)")
            return
        }
        var objects = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        status = AudioObjectGetPropertyData(system, &address, 0, nil, &size, &objects)
        guard status == noErr else {
            Out.row("list of process objects", "refused, OSStatus \(status)")
            return
        }
        var owners = Tally<String>()
        var withPID = 0
        var input = 0
        var output = 0
        var rows: [String] = []
        for object in objects {
            guard let pid: pid_t = read(object, kAudioProcessPropertyPID) else { continue }
            withPID += 1
            let entry = LibProc.entry(pid)
            owners.add(entry.owner.rawValue)
            let usesInput = (read(object, kAudioProcessPropertyIsRunningInput) as UInt32?) ?? 0
            let usesOutput = (read(object, kAudioProcessPropertyIsRunningOutput) as UInt32?) ?? 0
            if usesInput != 0 { input += 1 }
            if usesOutput != 0 { output += 1 }
            rows.append("pid \(pid) \(sanitized(entry.name, limit: 32)) input \(usesInput) output \(usesOutput)")
        }
        Out.row("process objects", objects.count)
        Out.row("  with a readable pid", withPID)
        Out.row("  by owner of the process", owners.summary)
        Out.row("  with audio input running now", input)
        Out.row("  with audio output running now", output)
        Out.note("Attribution of microphone use to a pid, with no permission and no entitlement.")
        if options.has("detail") {
            Out.section("Detail (machine-specific; do not paste into public documents)")
            rows.forEach { print("  \($0)") }
        }
    }

    private static func read<Value>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> Value? {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var size = UInt32(MemoryLayout<Value>.size)
        let storage = UnsafeMutablePointer<Value>.allocate(capacity: 1)
        defer { storage.deallocate() }
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, storage) == noErr,
              size == UInt32(MemoryLayout<Value>.size)
        else { return nil }
        return storage.pointee
    }
}
