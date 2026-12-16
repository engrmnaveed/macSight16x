// SPDX-License-Identifier: Apache-2.0

// swiftformat:disable all

// Every spelling the client may not use, one to a line, for the self-test of Scripts/check-notify-only: each line must
// give exactly the finding it marks, with the name as its text, so that a name taken out of a list, or a pattern made
// narrower, is noticed. This file is never built: no target or package includes Scripts/fixtures.

// .init(  // expect: forge=.init(
// .init  // expect: forge=.init
// .allocate(  // expect: forge=.allocate(
// UnsafePointer<UInt8>(bitPattern:  // expect: forge=UnsafePointer<UInt8>(bitPattern:, pointer=UnsafePointer
// mutating:  // expect: pointer=mutating:
// .advanced(by  // expect: pointer=.advanced(by
// message[  // expect: message=message[
// .seq_num  // expect: message=.seq_num
// reflecting:  // expect: message=reflecting:
// .sync {  // expect: hold=.sync {
// _preconditionFailure  // expect: loading=_preconditionFailure
// @unchecked  // expect: sendable=@unchecked
// nonisolated(unsafe)  // expect: sendable=nonisolated(unsafe)
// @preconcurrency  // expect: sendable=@preconcurrency
// deadline  // expect: deadline=deadline
