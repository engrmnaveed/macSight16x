// SPDX-License-Identifier: Apache-2.0

// swiftformat:disable all

// The refused names of ../Shared/Names.swift, where they are allowed: the host's own folder is not compiled into the
// filter. Nothing in this file is marked. This file is never built: no target or package includes Scripts/fixtures.

import Foundation

func hostNames(_ token: inout audit_token_t) -> Int {
    var two = 2
    _ = withUnsafeMutableBytes(of: &two) { $0.count }
    _ = withUnsafeMutablePointer(to: &token) { $0.withMemoryRebound(to: integer_t.self, capacity: 8) { $0.pointee } }
    let object = Unmanaged.passUnretained(token as AnyObject).toOpaque()
    object.storeBytes(of: 1, as: UInt8.self)
    let made: [Int] = .init()
    memcpy(&two, &two, 0)
    return made.count
}
