// SPDX-License-Identifier: Apache-2.0

// swiftformat:disable all

// The refused names of ../Shared/Names.swift, where they are allowed: tests are not compiled into the filter, and the
// spike's own tests read a token's memory this way. Nothing in this file is marked. This file is never built: no
// target or package includes Scripts/fixtures.

import Foundation

func testNames(_ token: inout audit_token_t) -> Int {
    let status = withUnsafeMutablePointer(to: &token) { pointer in
        pointer.withMemoryRebound(to: integer_t.self, capacity: 8) { $0.pointee }
    }
    let data = withUnsafeBytes(of: token) { Data($0) }
    let made: Data = .init()
    return Int(status) + data.count + made.count
}
