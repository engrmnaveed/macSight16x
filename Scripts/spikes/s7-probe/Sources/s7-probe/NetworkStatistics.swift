// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation

// UNDOCUMENTED INTERFACE. MEASUREMENT ONLY.
//
// This file loads the private NetworkStatistics framework, the one the system's `nettop` tool
// is built on. Apple publishes no header and no documentation for it. The function names come
// from the SDK's own stub (NetworkStatistics.tbd); the argument lists are not published and
// were confirmed here only by calling them. Any of it can change in any macOS update.
//
// Spike S7 uses it for two things: to see what it would add over the documented interfaces,
// and as the reference against which polling with `libproc` is scored. Nothing here may be
// copied into the product unless the project owner agrees to adopt an undocumented interface.

/// One network flow as the private framework reports it.
struct StatisticsFlow: Sendable {
    let id: Int
    var addedAt: Double
    var removedAt: Double?
    /// True when the flow was already open when the probe started watching.
    var existedAtStart: Bool
    var described = false
    var pid: pid_t?
    var provider = ""
    var tcpState = ""
    var local: Endpoint?
    var remote: Endpoint?
    var receivedBytes: UInt64 = 0
    var sentBytes: UInt64 = 0
    var countsSeen = false

    var isTCP: Bool { provider.uppercased().contains("TCP") }
    var isUDP: Bool { provider.uppercased().contains("UDP") }
    var isQUIC: Bool { provider.uppercased().contains("QUIC") }
    var isUserSpace: Bool {
        let name = provider.lowercased()
        return name.contains("user") || name.contains("quic") || name.contains("subflow") || name.contains("conn")
    }

    var hasRemote: Bool {
        guard let remote else { return false }
        return remote.port != 0 && !remote.address.isWildcard
    }
}

/// Watches flows through the private framework.
///
/// `@unchecked Sendable`: the framework calls back on one serial queue, the probe reads from
/// another thread, and every access to the mutable state goes through `lock`.
final class StatisticsWatcher: @unchecked Sendable {
    private typealias SourceAddedBlock = @convention(block) (OpaquePointer?, UnsafeMutableRawPointer?) -> Void
    private typealias DictionaryBlock = @convention(block) (CFDictionary?) -> Void
    private typealias VoidBlock = @convention(block) () -> Void

    private typealias CreateFunction =
        @convention(c) (CFAllocator?, DispatchQueue, SourceAddedBlock) -> OpaquePointer?
    private typealias ManagerFunction = @convention(c) (OpaquePointer?) -> Int32
    private typealias ManagerQueryFunction = @convention(c) (OpaquePointer?, VoidBlock?) -> Int32
    private typealias SetDictionaryBlockFunction = @convention(c) (OpaquePointer?, DictionaryBlock?) -> Void
    private typealias SetVoidBlockFunction = @convention(c) (OpaquePointer?, VoidBlock?) -> Void
    private typealias SourceFunction = @convention(c) (OpaquePointer?) -> Int32

    static let frameworkPath = "/System/Library/PrivateFrameworks/NetworkStatistics.framework/NetworkStatistics"

    private let queue = DispatchQueue(label: "s7-probe.statistics")
    private let lock = NSLock()
    private var manager: OpaquePointer?
    private var flows: [Int: StatisticsFlow] = [:]
    private var nextID = 0
    private var initialLoadDone = false
    private var descriptionKeys: Set<String> = []
    private var countKeys: Set<String> = []

    private let queryAllCounts: ManagerQueryFunction
    private let queryAllDescriptions: ManagerQueryFunction
    private let queryOneDescription: SourceFunction
    private let keys: Keys
    /// Live sources and how often each was asked again. Touched only on `queue`.
    private var sources: [Int: OpaquePointer] = [:]
    private var attempts: [Int: Int] = [:]

    /// Dictionary key names, read from the framework's exported string constants.
    private struct Keys {
        let pid: String
        let provider: String
        let tcpState: String
        let local: String
        let remote: String
        let received: String
        let sent: String
    }

    /// Returns nil when the framework or one of its functions is missing.
    init?(includeUDP: Bool = true) {
        guard let handle = dlopen(Self.frameworkPath, RTLD_NOW) else { return nil }
        func symbol<T>(_ name: String, as type: T.Type) -> T? {
            guard let address = dlsym(handle, name) else { return nil }
            return unsafeBitCast(address, to: type)
        }
        guard
            let create = symbol("NStatManagerCreate", as: CreateFunction.self),
            let addAllTCP = symbol("NStatManagerAddAllTCP", as: ManagerFunction.self),
            let addAllUDP = symbol("NStatManagerAddAllUDP", as: ManagerFunction.self),
            let queryCounts = symbol("NStatManagerQueryAllSources", as: ManagerQueryFunction.self),
            let queryDescriptions = symbol("NStatManagerQueryAllSourcesDescriptions", as: ManagerQueryFunction.self),
            let setDescriptionBlock = symbol("NStatSourceSetDescriptionBlock", as: SetDictionaryBlockFunction.self),
            let setCountsBlock = symbol("NStatSourceSetCountsBlock", as: SetDictionaryBlockFunction.self),
            let setRemovedBlock = symbol("NStatSourceSetRemovedBlock", as: SetVoidBlockFunction.self),
            let queryDescription = symbol("NStatSourceQueryDescription", as: SourceFunction.self)
        else { return nil }
        func constant(_ name: String) -> String? {
            guard let address = dlsym(handle, name) else { return nil }
            let reference = address.assumingMemoryBound(to: Unmanaged<CFString>?.self).pointee
            return reference.map { $0.takeUnretainedValue() as String }
        }
        guard
            let pidKey = constant("kNStatSrcKeyPID"),
            let providerKey = constant("kNStatSrcKeyProvider"),
            let tcpStateKey = constant("kNStatSrcKeyTCPState"),
            let localKey = constant("kNStatSrcKeyLocal"),
            let remoteKey = constant("kNStatSrcKeyRemote"),
            let receivedKey = constant("kNStatSrcKeyRxBytes"),
            let sentKey = constant("kNStatSrcKeyTxBytes")
        else { return nil }
        keys = Keys(
            pid: pidKey, provider: providerKey, tcpState: tcpStateKey,
            local: localKey, remote: remoteKey, received: receivedKey, sent: sentKey
        )
        queryAllCounts = queryCounts
        queryAllDescriptions = queryDescriptions
        queryOneDescription = queryDescription

        let added: SourceAddedBlock = { [weak self] source, _ in
            guard let self, let source else { return }
            let id = self.register()
            self.sources[id] = source
            setDescriptionBlock(source) { [weak self] dictionary in
                self?.apply(description: dictionary, to: id)
            }
            setCountsBlock(source) { [weak self] dictionary in
                self?.apply(counts: dictionary, to: id)
            }
            setRemovedBlock(source) { [weak self] in
                self?.markRemoved(id)
            }
            _ = queryDescription(source)
        }
        manager = create(kCFAllocatorDefault, queue, added)
        guard manager != nil else { return nil }
        _ = addAllTCP(manager)
        if includeUDP { _ = addAllUDP(manager) }
    }

    private func register() -> Int {
        lock.lock()
        defer { lock.unlock() }
        let id = nextID
        nextID += 1
        flows[id] = StatisticsFlow(id: id, addedAt: monotonicSeconds(), existedAtStart: !initialLoadDone)
        return id
    }

    private func apply(description dictionary: CFDictionary?, to id: Int) {
        guard let values = dictionary as NSDictionary? as? [String: Any] else { return }
        lock.lock()
        defer { lock.unlock() }
        descriptionKeys.formUnion(values.keys)
        guard var flow = flows[id] else { return }
        flow.described = true
        if let pid = values[keys.pid] as? NSNumber { flow.pid = pid.int32Value }
        if let provider = values[keys.provider] as? String { flow.provider = provider }
        if let state = values[keys.tcpState] as? String { flow.tcpState = state }
        if let local = values[keys.local] as? Data { flow.local = Self.endpoint(fromSocketAddress: local) }
        if let remote = values[keys.remote] as? Data { flow.remote = Self.endpoint(fromSocketAddress: remote) }
        readCounts(values, into: &flow)
        flows[id] = flow
        if !flow.hasRemote || flow.local?.port == 0 { askAgain(id) }
    }

    /// A socket is reported when it is created, often before it is connected. Ask again a few
    /// times, with growing pauses, until the remote endpoint is known. Runs on `queue`.
    private func askAgain(_ id: Int) {
        let attempt = attempts[id, default: 0]
        guard attempt < 6 else { return }
        attempts[id] = attempt + 1
        let delay = 0.02 * Double(1 << attempt)
        queue.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, let source = self.sources[id] else { return }
            _ = self.queryOneDescription(source)
        }
    }

    private func apply(counts dictionary: CFDictionary?, to id: Int) {
        guard let values = dictionary as NSDictionary? as? [String: Any] else { return }
        lock.lock()
        defer { lock.unlock() }
        countKeys.formUnion(values.keys)
        guard var flow = flows[id] else { return }
        readCounts(values, into: &flow)
        flows[id] = flow
    }

    private func readCounts(_ values: [String: Any], into flow: inout StatisticsFlow) {
        if let received = values[keys.received] as? NSNumber {
            flow.receivedBytes = received.uint64Value
            flow.countsSeen = true
        }
        if let sent = values[keys.sent] as? NSNumber {
            flow.sentBytes = sent.uint64Value
            flow.countsSeen = true
        }
    }

    private func markRemoved(_ id: Int) {
        sources.removeValue(forKey: id)
        attempts.removeValue(forKey: id)
        lock.lock()
        defer { lock.unlock() }
        flows[id]?.removedAt = monotonicSeconds()
    }

    private static func endpoint(fromSocketAddress data: Data) -> Endpoint? {
        let bytes = [UInt8](data)
        guard bytes.count >= 8 else { return nil }
        let family = Int32(bytes[1])
        let port = UInt16(bytes[2]) << 8 | UInt16(bytes[3])
        if family == AF_INET {
            return Endpoint(address: IPAddress(Array(bytes[4..<8])), port: port)
        }
        if family == AF_INET6, bytes.count >= 24 {
            return Endpoint(address: IPAddress(Array(bytes[8..<24])), port: port)
        }
        return nil
    }

    /// Asks for fresh byte counts and descriptions of every flow and waits until they have arrived.
    func refresh(timeout: Double = 5) {
        let group = DispatchGroup()
        group.enter()
        _ = queryAllDescriptions(manager) { group.leave() }
        group.enter()
        _ = queryAllCounts(manager) { group.leave() }
        _ = group.wait(timeout: .now() + timeout)
        queue.sync {}
    }

    /// Call once after the first `refresh`: flows registered from now on are new ones.
    func finishInitialLoad() {
        lock.lock()
        initialLoadDone = true
        lock.unlock()
    }

    func snapshot() -> [StatisticsFlow] {
        lock.lock()
        defer { lock.unlock() }
        return flows.values.sorted { $0.id < $1.id }
    }

    /// Names of the fields the framework reported. Field names are part of the interface, not machine data.
    func reportedKeys() -> (description: [String], counts: [String]) {
        lock.lock()
        defer { lock.unlock() }
        return (descriptionKeys.sorted(), countKeys.sorted())
    }
}
