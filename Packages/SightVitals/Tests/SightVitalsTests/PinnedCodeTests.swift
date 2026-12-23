// SPDX-License-Identifier: Apache-2.0

@testable import SightVitals
import Testing

/// Four files ask the system on behalf of others: `DeviceRegistry.swift` the I/O registry, `HIDEventSystem.swift` the
/// HID event system, which also carries keys and pointers, `SMCConnection.swift` the System Management Controller,
/// which can also be written to, and `ReportLibrary.swift` the library of energy counters, which reports on much else.
/// No test can stand in for them and note what they ask for by themselves, and a test that looks for the names of calls
/// misses the next way to write one. So their code is compared, whole, with the copy below, and so are the two files
/// that say what is asked of the controller. Comments and empty lines do not count.
///
/// A test that fails here is not mended by copying the new code over the old. Read the change first: each call must be
/// one that docs/decisions.md #42 allows, must ask for what its caller names and nothing else, and must be made in this
/// one place. Then change the copy in the same commit, so that whoever reviews it sees both.
struct PinnedCodeTests {
    @Test func `the file that calls the registry is, line for line, the one that was reviewed`() throws {
        let code = try DeviceRegistryTests.code(of: DeviceRegistryTests.sources.appending(path: "DeviceRegistry.swift"))
        #expect(code == deviceRegistryCode)
    }

    @Test func `the file that calls the HID event system is, line for line, the one that was reviewed`() throws {
        let code = try DeviceRegistryTests.code(of: HIDEventSystemTests.file)
        #expect(code == hidEventSystemCode)
    }

    @Test func `the files that call the fans' controller, and say what is sent, are the ones that were reviewed`(
    ) throws {
        let reviewed = [
            "SMCConnection.swift": smcConnectionCode, "SMCBlock.swift": smcBlockCode, "FanKey.swift": fanKeyCode,
        ]
        for (name, copy) in reviewed {
            let code = try DeviceRegistryTests.code(of: DeviceRegistryTests.sources.appending(path: "Fans/" + name))
            #expect(code == copy, "\(name)")
        }
    }

    @Test func `the file that calls the library of energy counters is, line for line, the one that was reviewed`(
    ) throws {
        let code = try DeviceRegistryTests.code(of: ReportLibraryTests.file)
        #expect(code == reportLibraryCode)
    }
}

private let deviceRegistryCode = #"""
import Foundation
import IOKit
enum DeviceRegistry {
    typealias Finder = @Sendable (_ className: String) -> KeyedValues?
    static func firstEntry(ofClass className: String) -> KeyedValues? {
        guard let matching = IOServiceMatching(className) else { return nil }
        let service = IOServiceGetMatchingService(kIOMainPortDefault, matching)
        guard service != 0 else { return nil }
        let entry = Handle(service)
        return KeyedValues { key in
            IORegistryEntryCreateCFProperty(entry.service, key as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue()
        }
    }
    private final class Handle {
        let service: io_service_t
        init(_ service: io_service_t) {
            self.service = service
        }
        deinit {
            IOObjectRelease(service)
        }
    }
}
"""#

private let hidEventSystemCode = #"""
import Darwin
import Foundation
import IOKit.hidsystem
struct HIDService: Sendable {
    let conforms: @Sendable (_ usagePage: UInt32, _ usage: UInt32) -> Bool
    let text: @Sendable (_ property: String) -> String?
    let identifier: @Sendable () -> UInt64?
    let value: @Sendable (_ eventType: Int64, _ field: Int32) -> Double?
}
enum HIDEventSystem {
    typealias Finder = @Sendable (_ matching: [String: Int]) -> [HIDService]?
    static func services(matching: [String: Int]) -> [HIDService]? {
        guard let functions, let client = functions.create(kCFAllocatorDefault)?.takeRetainedValue() else { return nil }
        functions.setMatching(client, matching as CFDictionary)
        guard let services = IOHIDEventSystemClientCopyServices(client) as? [IOHIDServiceClient] else { return nil }
        return services.map { service in
            let handle = Handle(functions: functions, client: client, service: service)
            return HIDService(
                conforms: handle.conforms, text: handle.text, identifier: handle.identifier, value: handle.value
            )
        }
    }
    private static let functions: HIDFunctions? = {
        guard let library = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_NOW) else { return nil }
        return HIDFunctions { dlsym(library, $0) }
    }()
    private final class Handle: @unchecked Sendable {
        private let functions: HIDFunctions
        private let client: IOHIDEventSystemClient
        private let service: IOHIDServiceClient
        init(functions: HIDFunctions, client: IOHIDEventSystemClient, service: IOHIDServiceClient) {
            self.functions = functions
            self.client = client
            self.service = service
        }
        @Sendable func conforms(_ usagePage: UInt32, _ usage: UInt32) -> Bool {
            IOHIDServiceClientConformsTo(service, usagePage, usage) != 0
        }
        @Sendable func text(_ property: String) -> String? {
            IOHIDServiceClientCopyProperty(service, property as CFString) as? String
        }
        @Sendable func identifier() -> UInt64? {
            IOHIDServiceClientGetRegistryID(service) as? UInt64
        }
        @Sendable func value(_ eventType: Int64, _ field: Int32) -> Double? {
            guard let event = functions.copyEvent(service, eventType, nil, 0)?.takeRetainedValue() else { return nil }
            return functions.floatValue(event, field)
        }
    }
}
struct HIDFunctions: Sendable {
    typealias Create = @convention(c) @Sendable (CFAllocator?) -> Unmanaged<IOHIDEventSystemClient>?
    typealias SetMatching = @convention(c) @Sendable (IOHIDEventSystemClient, CFDictionary) -> Void
    typealias CopyEvent = @convention(c) @Sendable (IOHIDServiceClient, Int64, CFTypeRef?, UInt32)
        -> Unmanaged<CFTypeRef>?
    typealias FloatValue = @convention(c) @Sendable (CFTypeRef, Int32) -> Double
    let create: Create
    let setMatching: SetMatching
    let copyEvent: CopyEvent
    let floatValue: FloatValue
    init?(symbol: (String) -> UnsafeMutableRawPointer?) {
        guard let create = symbol("IOHIDEventSystemClientCreate"),
              let setMatching = symbol("IOHIDEventSystemClientSetMatching"),
              let copyEvent = symbol("IOHIDServiceClientCopyEvent"),
              let floatValue = symbol("IOHIDEventGetFloatValue")
        else { return nil }
        self.create = unsafeBitCast(create, to: Create.self)
        self.setMatching = unsafeBitCast(setMatching, to: SetMatching.self)
        self.copyEvent = unsafeBitCast(copyEvent, to: CopyEvent.self)
        self.floatValue = unsafeBitCast(floatValue, to: FloatValue.self)
    }
}
"""#

private let reportLibraryCode = #"""
import Darwin
import Foundation
struct ReportedChannel: Sendable, Equatable {
    let name: String
    let unit: String?
    let value: Int64
}
enum ReportLibrary {
    typealias Choice = @Sendable (_ channelName: String) -> Bool
    typealias Opener = @Sendable (_ group: String, _ isWanted: @escaping Choice) throws(ReportFailure) -> Reader
    typealias Reader = @Sendable () -> [ReportedChannel]?
    static func subscribe(to group: String, where isWanted: @escaping Choice) throws(ReportFailure) -> Reader {
        guard let functions else { throw .noLibrary }
        return try subscribe(to: group, where: isWanted, through: functions)
    }
    static func subscribe(
        to group: String, where isWanted: @escaping Choice, through functions: ReportFunctions
    ) throws(ReportFailure) -> Reader {
        let given = functions.copyChannels(group as CFString, nil, 0, 0, 0)?.takeRetainedValue()
        guard let listed = given as? NSDictionary else { throw .noChannels }
        let wanted = functions.channels(in: listed).filter { channel in
            functions.name(of: channel, in: group).map(isWanted) ?? false
        }
        guard !wanted.isEmpty else { throw .noChannels }
        let chosen = NSMutableDictionary(dictionary: listed)
        chosen[ReportFunctions.channelsKey] = wanted
        var answer: Unmanaged<CFTypeRef>?
        let subscription = functions.createSubscription(nil, chosen, &answer, 0, nil)?.takeRetainedValue()
        let subscribed = answer?.takeRetainedValue() as? NSDictionary
        guard let subscription, let subscribed else { throw .refused }
        let handle = Handle(functions: functions, subscription: subscription, channels: subscribed)
        return { handle.read(group, isWanted) }
    }
    private static let functions: ReportFunctions? = {
        guard let library = dlopen("/usr/lib/libIOReport.dylib", RTLD_NOW) else { return nil }
        return ReportFunctions { dlsym(library, $0) }
    }()
    private final class Handle: @unchecked Sendable {
        private let functions: ReportFunctions
        private let subscription: CFTypeRef
        private let channels: CFDictionary
        init(functions: ReportFunctions, subscription: CFTypeRef, channels: CFDictionary) {
            self.functions = functions
            self.subscription = subscription
            self.channels = channels
        }
        func read(_ group: String, _ isWanted: Choice) -> [ReportedChannel]? {
            let given = functions.createSamples(subscription, channels, nil)?.takeRetainedValue()
            guard let report = given as? NSDictionary else { return nil }
            return functions.channels(in: report).compactMap { channel in
                guard let name = functions.name(of: channel, in: group), isWanted(name) else { return nil }
                return ReportedChannel(
                    name: name,
                    unit: functions.channelUnit(channel)?.takeUnretainedValue() as? String,
                    value: functions.integerValue(channel, 0)
                )
            }
        }
    }
}
struct ReportFunctions: Sendable {
    typealias CopyChannels = @convention(c) @Sendable (CFString, CFString?, UInt64, UInt64, UInt64)
        -> Unmanaged<CFTypeRef>?
    typealias CreateSubscription = @convention(c) @Sendable (
        CFAllocator?, CFMutableDictionary, UnsafeMutablePointer<Unmanaged<CFTypeRef>?>, UInt64, CFTypeRef?
    ) -> Unmanaged<CFTypeRef>?
    typealias CreateSamples = @convention(c) @Sendable (CFTypeRef, CFDictionary, CFTypeRef?)
        -> Unmanaged<CFTypeRef>?
    typealias ChannelText = @convention(c) @Sendable (CFDictionary) -> Unmanaged<CFTypeRef>?
    typealias IntegerValue = @convention(c) @Sendable (CFDictionary, Int32) -> Int64
    static let channelsKey = "IOReportChannels"
    let copyChannels: CopyChannels
    let createSubscription: CreateSubscription
    let createSamples: CreateSamples
    let channelGroup: ChannelText
    let channelName: ChannelText
    let channelUnit: ChannelText
    let integerValue: IntegerValue
    init?(symbol: (String) -> UnsafeMutableRawPointer?) {
        guard let copyChannels = symbol("IOReportCopyChannelsInGroup"),
              let createSubscription = symbol("IOReportCreateSubscription"),
              let createSamples = symbol("IOReportCreateSamples"),
              let channelGroup = symbol("IOReportChannelGetGroup"),
              let channelName = symbol("IOReportChannelGetChannelName"),
              let channelUnit = symbol("IOReportChannelGetUnitLabel"),
              let integerValue = symbol("IOReportSimpleGetIntegerValue")
        else { return nil }
        self.copyChannels = unsafeBitCast(copyChannels, to: CopyChannels.self)
        self.createSubscription = unsafeBitCast(createSubscription, to: CreateSubscription.self)
        self.createSamples = unsafeBitCast(createSamples, to: CreateSamples.self)
        self.channelGroup = unsafeBitCast(channelGroup, to: ChannelText.self)
        self.channelName = unsafeBitCast(channelName, to: ChannelText.self)
        self.channelUnit = unsafeBitCast(channelUnit, to: ChannelText.self)
        self.integerValue = unsafeBitCast(integerValue, to: IntegerValue.self)
    }
    func channels(in list: NSDictionary) -> [NSDictionary] {
        list[Self.channelsKey] as? [NSDictionary] ?? []
    }
    func name(of channel: NSDictionary, in group: String) -> String? {
        guard channelGroup(channel)?.takeUnretainedValue() as? String == group else { return nil }
        return channelName(channel)?.takeUnretainedValue() as? String
    }
}
"""#

private let smcConnectionCode = #"""
import Darwin
import IOKit
enum SMCConnection {
    typealias Opener = @Sendable (_ className: String) throws(SMCFailure) -> Sender
    typealias Sender = @Sendable (SMCBlock) throws(SMCFailure) -> [UInt8]
    static func open(_ className: String) throws(SMCFailure) -> Sender {
        guard let matching = IOServiceMatching(className) else { throw .noDriver }
        let service = IOServiceGetMatchingService(kIOMainPortDefault, matching)
        guard service != 0 else { throw .noDriver }
        defer { IOObjectRelease(service) }
        var connection: io_connect_t = 0
        let status = IOServiceOpen(service, mach_task_self_, 0, &connection)
        guard status == KERN_SUCCESS else { throw .refused(status) }
        return sender(on: connection)
    }
    static func sender(on connection: io_connect_t) -> Sender {
        let handle = Handle(connection)
        return { block throws(SMCFailure) in try handle.send(block) }
    }
    private static let questions = Set(
        ([FanKey.count] + FanKey.fans.flatMap { [$0.speed, $0.minimum, $0.maximum] })
            .flatMap { [SMCBlock.layout(of: $0).bytes, SMCBlock.value(of: $0).bytes] }
    )
    private static func isQuestion(_ bytes: [UInt8]) -> Bool {
        bytes.count == SMCBlock.size && [5, 9].contains(bytes[42]) && questions.contains(bytes)
    }
    private final class Handle: Sendable {
        private let connection: io_connect_t
        init(_ connection: io_connect_t) {
            self.connection = connection
        }
        deinit {
            IOServiceClose(connection)
        }
        func send(_ block: SMCBlock) throws(SMCFailure) -> [UInt8] {
            let bytes = block.bytes
            guard isQuestion(bytes) else { throw .notAQuestion }
            var answer = [UInt8](repeating: 0, count: SMCBlock.size)
            var size = answer.count
            let status = IOConnectCallStructMethod(connection, 2, bytes, bytes.count, &answer, &size)
            guard status == KERN_SUCCESS else { throw .refused(status) }
            return Array(answer.prefix(size))
        }
    }
}
"""#

private let smcBlockCode = #"""
struct SMCBlock: Sendable {
    static let size = 80
    private enum Question: UInt8 {
        case value = 5
        case layout = 9
    }
    private(set) var bytes: [UInt8]
    static func layout(of key: FanKey) -> SMCBlock {
        SMCBlock(.layout, key, size: 0)
    }
    static func value(of key: FanKey) -> SMCBlock {
        SMCBlock(.value, key, size: UInt32(key.layout.size))
    }
    private init(_ question: Question, _ key: FanKey, size: UInt32) {
        var bytes = [UInt8](repeating: 0, count: Self.size)
        bytes.replaceSubrange(0 ..< 4, with: Self.lowestFirst(key.code))
        bytes.replaceSubrange(28 ..< 32, with: Self.lowestFirst(size))
        bytes[42] = question.rawValue
        self.bytes = bytes
    }
    private static func lowestFirst(_ number: UInt32) -> [UInt8] {
        withUnsafeBytes(of: number.littleEndian) { Array($0) }
    }
}
"""#

private let fanKeyCode = #"""
struct FanKey: Hashable, Sendable {
    enum Layout: Sendable {
        case byte
        case float
        var typeCode: UInt32 {
            switch self {
            case .byte: FanKey.code("ui8 ")
            case .float: FanKey.code("flt ")
            }
        }
        var size: Int {
            switch self {
            case .byte: 1
            case .float: 4
            }
        }
    }
    struct Fan: Sendable {
        let index: Int
        let speed: FanKey
        let minimum: FanKey
        let maximum: FanKey
    }
    static let count = FanKey("FNum", .byte)
    static let fans = (0 ..< 10).map { index in
        Fan(
            index: index,
            speed: FanKey("F\(index)Ac", .float),
            minimum: FanKey("F\(index)Mn", .float),
            maximum: FanKey("F\(index)Mx", .float)
        )
    }
    private(set) var code: UInt32
    private(set) var layout: Layout
    private init(_ name: String, _ layout: Layout) {
        code = Self.code(name)
        self.layout = layout
    }
    private static func code(_ name: String) -> UInt32 {
        name.utf8.reduce(0) { $0 << 8 | UInt32($1) }
    }
}
"""#
