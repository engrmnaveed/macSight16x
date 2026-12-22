// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
import Network
import S3Shared
import Synchronization

/// The real system, used on the test Mac only. Everything here sends traffic off the Mac or starts a program, so no
/// test calls it.
struct LiveSystem: LabSystem {
    /// This program's own file, as the system gives it.
    let ownFile: URL

    static func current() -> LiveSystem? {
        Bundle.main.executableURL.map { LiveSystem(ownFile: $0) }
    }

    func pageOverSocket() -> PageFetch? {
        let deadline = uptimeNanoseconds() + LabPlan.stepTimeoutNs
        guard case let .found(address?) = Resolver.look(up: Fixed.publicHost, port: 80) else {
            return nil
        }
        let connection = LabSocket.connect(to: address, untilNs: deadline)
        guard connection >= 0 else {
            return nil
        }
        defer { close(connection) }
        guard let local = LabSocket.localAddress(connection),
              LabSocket.send(connection, LabPlan.pageRequest, untilNs: deadline)
        else {
            return nil
        }
        let bytes = LabSocket.drain(connection, limit: LabPlan.pageLimit, untilNs: deadline)
        return PageFetch(local: local, remote: address, bytes: bytes)
    }

    func pageOverNetwork() -> PageFetch? {
        NetworkPage().fetch()
    }

    func lookUp(_ name: String) -> Bool {
        switch Resolver.look(up: name, port: 80) {
        case .found, .noSuchName: true
        case .failed: false
        }
    }

    func startChild(_ kind: ChildKind, port: UInt16) -> (any StartedChild)? {
        switch kind {
        case .short:
            RunningChild(ownFile, [LabArguments.child, String(port)])
        case .otherName:
            RunningChild(
                URL(fileURLWithPath: "/usr/bin/curl"),
                ["--disable", "--silent", "--noproxy", "*", "--max-time", "5", "http://127.0.0.1:\(port)/"]
            )
        }
    }

    func networkQuality(started: (Int32) -> Void) -> NetworkQualityRecord {
        let began = uptimeNanoseconds()
        let output = Pipe()
        // `-f h2` keeps it to HTTP/2, which is TCP: only TCP has the sequence numbers that show a lost packet. `-c`
        // may take a file name after it, so it stands last.
        let program = URL(fileURLWithPath: "/usr/bin/networkQuality")
        guard let child = RunningChild(program, ["-f", "h2", "-c"], output: output) else {
            return NetworkQualityRecord(ending: .notStarted)
        }
        started(child.process)
        let deadline = began + LabPlan.networkQualityTimeoutNs
        let text = NetworkQualityOutput.read(output.fileHandleForReading.fileDescriptor, untilNs: deadline)
        var record = NetworkQualityOutput.record(of: text)
        record.ending = child.finish(untilNs: deadline)
        record.elapsedNs = uptimeNanoseconds() - began
        return record
    }
}

/// A name lookup through the system's resolver.
enum Resolver {
    enum Answer {
        /// The first address given, if it was IPv4 or IPv6.
        case found(SocketAddress?)
        case noSuchName
        case failed
    }

    static func look(up name: String, port: UInt16) -> Answer {
        var hints = addrinfo()
        hints.ai_family = AF_UNSPEC
        hints.ai_socktype = SOCK_STREAM
        hints.ai_protocol = IPPROTO_TCP
        var list: UnsafeMutablePointer<addrinfo>?
        let status = getaddrinfo(name, String(port), &hints, &list)
        defer {
            if list != nil {
                freeaddrinfo(list)
            }
        }
        guard status == 0 else {
            return status == EAI_NONAME ? .noSuchName : .failed
        }
        guard let first = list?.pointee, let address = first.ai_addr else {
            return .found(nil)
        }
        var storage = sockaddr_storage()
        let length = min(Int(first.ai_addrlen), MemoryLayout<sockaddr_storage>.size)
        withUnsafeMutableBytes(of: &storage) {
            $0.copyMemory(from: UnsafeRawBufferPointer(start: address, count: length))
        }
        return .found(SocketAddress(storage))
    }
}

/// The public page over the Network framework, with TLS.
private final class NetworkPage: Sendable {
    private struct State {
        var ends: (local: SocketAddress, remote: SocketAddress)?
        var bytes = 0
        var isDone = false
    }

    private let state = Mutex(State())
    private let done = DispatchSemaphore(value: 0)

    func fetch() -> PageFetch? {
        guard let port = NWEndpoint.Port(rawValue: 443) else {
            return nil
        }
        let connection = NWConnection(host: NWEndpoint.Host(Fixed.publicHost), port: port, using: .tls)
        connection.stateUpdateHandler = { [weak connection] change in
            switch change {
            case .ready:
                if let connection {
                    self.isReady(connection)
                }
            case .failed, .cancelled:
                self.finish()
            default:
                break
            }
        }
        connection.start(queue: DispatchQueue(label: "s3-lab.page"))
        _ = done.wait(timeout: .now() + .nanoseconds(Int(LabPlan.stepTimeoutNs)))
        connection.cancel()
        return state.withLock { state in
            state.ends.map { PageFetch(local: $0.local, remote: $0.remote, bytes: state.bytes) }
        }
    }

    private func isReady(_ connection: NWConnection) {
        let path = connection.currentPath
        if let local = Self.address(path?.localEndpoint), let remote = Self.address(path?.remoteEndpoint) {
            state.withLock { $0.ends = (local, remote) }
        }
        connection.send(content: Data(LabPlan.pageRequest), completion: .contentProcessed { error in
            if error != nil {
                self.finish()
            }
        })
        receive(connection)
    }

    private func receive(_ connection: NWConnection) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 4096) { data, _, isComplete, error in
            let bytes = self.state.withLock { state in
                state.bytes += data?.count ?? 0
                return state.bytes
            }
            if isComplete || error != nil || bytes >= LabPlan.pageLimit {
                self.finish()
            } else {
                self.receive(connection)
            }
        }
    }

    private func finish() {
        let isFirst = state.withLock { state in
            defer { state.isDone = true }
            return !state.isDone
        }
        if isFirst {
            done.signal()
        }
    }

    private static func address(_ endpoint: NWEndpoint?) -> SocketAddress? {
        guard case let .hostPort(host, port) = endpoint else {
            return nil
        }
        switch host {
        case let .ipv4(address): return SocketAddress(bytes: Array(address.rawValue), port: port.rawValue)
        case let .ipv6(address): return SocketAddress(bytes: Array(address.rawValue), port: port.rawValue)
        default: return nil
        }
    }
}

/// A program the lab names in its own code, started with fixed arguments, an empty environment and no input: never
/// through a shell, and never with text from anywhere else.
private final class RunningChild: StartedChild, @unchecked Sendable {
    /// `Process` is not Sendable; the lab uses it on the one thread that started it.
    private let child = Process()

    var process: Int32 {
        child.processIdentifier
    }

    init?(_ program: URL, _ arguments: [String], output: Pipe? = nil) {
        child.executableURL = program
        child.arguments = arguments
        child.environment = [:]
        child.standardInput = FileHandle.nullDevice
        child.standardError = FileHandle.nullDevice
        child.standardOutput = output ?? FileHandle.nullDevice
        do {
            try child.run()
        } catch {
            return nil
        }
    }

    func finish(untilNs deadline: UInt64) -> ChildEnding {
        waitForEnd(untilNs: deadline)
        guard !child.isRunning else {
            child.terminate()
            waitForEnd(untilNs: uptimeNanoseconds() + 1_000_000_000)
            if child.isRunning {
                kill(child.processIdentifier, SIGKILL)
            }
            return .timedOut
        }
        return child.terminationReason == .exit && child.terminationStatus == 0 ? .succeeded : .failed
    }

    private func waitForEnd(untilNs deadline: UInt64) {
        while child.isRunning, uptimeNanoseconds() < deadline {
            usleep(2000)
        }
    }
}

/// What `networkQuality` writes with `-c`: read up to a limit as untrusted text, and only three numbers of it kept.
enum NetworkQualityOutput {
    static let byteLimit = 65536
    /// Beyond this, in either sign, a value is not a measurement.
    static let valueLimit = 1e12

    /// Reads until the writer closes its end, the limit or `deadline`.
    static func read(_ descriptor: Int32, untilNs deadline: UInt64) -> [UInt8] {
        var bytes: [UInt8] = []
        var chunk = [UInt8](repeating: 0, count: 4096)
        while bytes.count < byteLimit, LabSocket.wait(descriptor, for: Int16(POLLIN), untilNs: deadline) {
            let count = chunk.withUnsafeMutableBytes { Darwin.read(descriptor, $0.baseAddress, $0.count) }
            guard count > 0 else {
                break
            }
            bytes += chunk.prefix(count)
        }
        return bytes
    }

    /// The names of the three numbers are those of spike S1's lab tool (**Verify** on each macOS version: a name that
    /// is gone gives nil).
    static func record(of text: [UInt8]) -> NetworkQualityRecord {
        var record = NetworkQualityRecord(ending: .failed)
        guard text.count <= byteLimit, let object = try? JSONSerialization.jsonObject(with: Data(text)),
              let fields = object as? [String: Any]
        else {
            return record
        }
        record.downlinkThousandths = thousandths(fields["dl_throughput"])
        record.uplinkThousandths = thousandths(fields["ul_throughput"])
        record.responsivenessThousandths = thousandths(fields["responsiveness"])
        return record
    }

    private static func thousandths(_ value: Any?) -> Int64? {
        guard let number = value as? Double, number.isFinite, abs(number) <= valueLimit else {
            return nil
        }
        return Int64(number * 1000)
    }
}
