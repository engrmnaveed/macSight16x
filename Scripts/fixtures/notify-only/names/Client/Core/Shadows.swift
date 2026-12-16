// SPDX-License-Identifier: Apache-2.0

// swiftformat:disable all
// swiftlint:disable identifier_name

// Every name an audited file takes from a system module, declared again, one to a line, for the self-test of
// Scripts/check-notify-only: each line must give exactly the finding it marks, with the name as its text, so that a
// name taken out of a list, or a pattern made narrower, is noticed. This file is never built: no target or package
// includes Scripts/fixtures.

func Array() {}  // expect: shadow=Array
func Bool() {}  // expect: shadow=Bool
func CChar() {}  // expect: shadow=CChar
func Darwin() {}  // expect: shadow=Darwin
func Dispatch() {}  // expect: shadow=Dispatch
func DispatchQueue() {}  // expect: shadow=DispatchQueue
func DispatchSource() {}  // expect: shadow=DispatchSource
func DispatchSourceTimer() {}  // expect: shadow=DispatchSourceTimer
func EEXIST() {}  // expect: shadow=EEXIST
func EINTR() {}  // expect: shadow=EINTR
func ENOENT() {}  // expect: shadow=ENOENT
func EndpointSecurity() {}  // expect: shadow=EndpointSecurity
func Foundation() {}  // expect: shadow=Foundation
func Int32() {}  // expect: shadow=Int32
func OpaquePointer() {}  // expect: pointer=OpaquePointer, shadow=OpaquePointer
func Sendable() {}  // expect: shadow=Sendable
func Swift() {}  // expect: shadow=Swift
func Synchronization() {}  // expect: shadow=Synchronization
func UInt32() {}  // expect: shadow=UInt32
func UInt64() {}  // expect: shadow=UInt64
func UInt8() {}  // expect: shadow=UInt8
func UnsafePointer() {}  // expect: pointer=UnsafePointer, shadow=UnsafePointer
func Void() {}  // expect: shadow=Void
func close() {}  // expect: shadow=close
func dispatchMain() {}  // expect: shadow=dispatchMain
func errno() {}  // expect: shadow=errno
func fstat() {}  // expect: io=fstat, shadow=fstat
func fsync() {}  // expect: io=fsync, shadow=fsync
func mkdir() {}  // expect: shadow=mkdir
func mode_t() {}  // expect: shadow=mode_t
func open() {}  // expect: shadow=open
func openat() {}  // expect: io=openat, shadow=openat
func renameat() {}  // expect: io=renameat, shadow=renameat
func stat() {}  // expect: shadow=stat
func sysctlbyname() {}  // expect: input=sysctlbyname, shadow=sysctlbyname
func uid_t() {}  // expect: shadow=uid_t
func unlinkat() {}  // expect: io=unlinkat, shadow=unlinkat
func withExtendedLifetime() {}  // expect: shadow=withExtendedLifetime

// swiftlint:enable identifier_name
