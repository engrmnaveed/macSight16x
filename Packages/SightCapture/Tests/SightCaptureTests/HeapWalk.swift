// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
@testable import SightCapture

/// An array of any element: how many bytes its elements' memory holds, and its elements.
protocol AnyStoredArray {
    var storageBytes: Int { get }
    var elementType: Any.Type { get }
    var elementCount: Int { get }
    var elements: [Any] { get }
}

extension Array: AnyStoredArray {
    var storageBytes: Int {
        capacity * MemoryLayout<Element>.stride
    }

    var elementType: Any.Type {
        Element.self
    }

    var elementCount: Int {
        count
    }

    var elements: [Any] {
        map(\.self)
    }
}

/// Adds up the heap memory a value of this package holds, by walking every property it stores.
///
/// The walk leaves nothing to whoever writes the next property. An array of any element is counted by its capacity; a
/// value whose type the walk knows to hold no memory counts nothing; any other type is walked by what it stores; and
/// one it can neither count nor walk (a pointer, a string, a dictionary) is named in `unknown`, which fails the test.
/// So a new buffer is counted, or the test stops until someone says how to count it.
struct HeapWalk {
    /// The bytes the values' arrays take from the allocator: each one's header and elements, as it rounds them up.
    private(set) var arrayBytes = 0
    /// The bytes the values' objects take from the allocator.
    private(set) var objectBytes = 0
    /// The bytes of file content the values hold: the elements of every array of bytes.
    private(set) var contentBytes = 0
    /// What the walk could not count, by where it is.
    private(set) var unknown: [String] = []

    var bytes: Int {
        arrayBytes + objectBytes
    }

    /// An array's header: its type, its reference count, its count and its capacity.
    private static let arrayHeader = 32

    /// The types that hold no memory of their own, and the set of block types to keep, which is the caller's.
    private static let plain: Set<ObjectIdentifier> = [
        ObjectIdentifier(Int.self), ObjectIdentifier(Int64.self), ObjectIdentifier(Bool.self),
        ObjectIdentifier(UInt8.self), ObjectIdentifier(UInt16.self), ObjectIdentifier(UInt32.self),
        ObjectIdentifier(UInt64.self), ObjectIdentifier(PcapngPacketContext.self), ObjectIdentifier(Set<UInt32>.self),
    ]

    init(_ value: Any) {
        add(value, at: "\(type(of: value))")
    }

    private mutating func add(_ value: Any, at path: String) {
        if Self.plain.contains(ObjectIdentifier(type(of: value))) {
            return
        }
        switch value {
        case let array as any AnyStoredArray:
            add(array: array, at: path)
        // These two print nothing of their bytes, so a mirror of them is empty.
        case let raw as PcapngBytes:
            add(array: raw.untrusted, at: path)
        case let text as PcapngText:
            add(array: text.bytes.untrusted, at: path)
        // The caller's: the file it opened.
        case is FileHandle:
            return
        default:
            walk(value, at: path)
        }
    }

    private mutating func add(array: any AnyStoredArray, at path: String) {
        if array.storageBytes > 0 {
            arrayBytes += malloc_good_size(Self.arrayHeader + array.storageBytes)
        }
        if array.elementType == UInt8.self {
            contentBytes += array.elementCount
        } else if !Self.plain.contains(ObjectIdentifier(array.elementType)) {
            for (index, element) in array.elements.enumerated() {
                add(element, at: "\(path)[\(index)]")
            }
        }
    }

    private mutating func walk(_ value: Any, at path: String) {
        let mirror = Mirror(reflecting: value)
        let isShown = switch mirror.displayStyle {
        case .optional, .enum, .tuple: true
        // A type that writes its own mirror shows what it likes, and a struct with nothing in it hides something.
        case .struct: !(value is any CustomReflectable) && !mirror.children.isEmpty
        case .class: !(value is any CustomReflectable)
        // A number, a pointer, a function, a string, a dictionary: nothing here says what it holds.
        default: false
        }
        guard isShown else {
            unknown.append("\(path): \(type(of: value))")
            return
        }
        if mirror.displayStyle == .class {
            objectBytes += malloc_size(Unmanaged.passUnretained(value as AnyObject).toOpaque())
        }
        for (index, child) in mirror.children.enumerated() {
            add(child.value, at: "\(path).\(child.label ?? String(index))")
        }
    }
}

/// The bytes of this process's heap in use now, by the allocator's own count.
///
/// In an ordinary process that is not exact: once many small blocks have come and gone it is out by tens of kilobytes,
/// by another amount in each process. It is exact in a process started with `MallocNanoZone=0` in its environment. The
/// `malloc` manual page does not list that variable, so no test sets it. Run a test that uses this count both ways: a
/// program may set the variable for all it starts, a shell included.
func heapInUse() -> Int {
    var statistics = malloc_statistics_t()
    malloc_zone_statistics(nil, &statistics)
    return Int(statistics.size_in_use)
}
