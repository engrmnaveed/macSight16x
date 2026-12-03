// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation

/// `userspace`: does a connection made by the system's own HTTP stack show up as a socket?
///
/// The probe makes one HTTPS request over TCP and one that asks for HTTP/3 (QUIC), then looks
/// at its own descriptors while each connection is still open. This is the only command that
/// connects to another machine: one HEAD request per pass to the URL given with `--url`.
enum UserSpaceCommand {
    static func run(_ options: Options) {
        let target = options.values["url"] ?? "https://www.apple.com/"
        guard let url = URL(string: target), url.scheme == "https" else {
            print("--url must be an https URL")
            return
        }
        let watcher = StatisticsWatcher()
        watcher?.refresh()
        watcher?.finishInitialLoad()

        var scanner = SocketScanner()
        let before = scanner.scan(pid: getpid())
        Out.section("Before any request")
        Out.row("Internet sockets in this process", before.sockets.count)
        Out.row("user-space networking descriptors", before.channelCount)

        for wantsHTTP3 in [false, true] {
            measure(url: url, wantsHTTP3: wantsHTTP3, scanner: &scanner, watcher: watcher)
        }
    }

    private static func measure(url: URL, wantsHTTP3: Bool, scanner: inout SocketScanner, watcher: StatisticsWatcher?) {
        Out.section(wantsHTTP3 ? "Request that asks for HTTP/3 (QUIC over UDP)" : "Request over TCP (HTTP/2 or HTTP/1.1)")
        let configuration = URLSessionConfiguration.ephemeral
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        let recorder = ProtocolRecorder()
        let session = URLSession(configuration: configuration, delegate: recorder, delegateQueue: nil)
        defer { session.invalidateAndCancel() }

        var protocolName = ""
        // The first QUIC attempt can fall back to TCP; a second request reuses what was learned.
        for _ in 0..<(wantsHTTP3 ? 3 : 1) {
            var request = URLRequest(url: url)
            request.httpMethod = "HEAD"
            request.assumesHTTP3Capable = wantsHTTP3
            let done = DispatchSemaphore(value: 0)
            let task = session.dataTask(with: request) { _, _, _ in done.signal() }
            task.resume()
            if done.wait(timeout: .now() + 15) == .timedOut {
                Out.row("request", "timed out")
                return
            }
            protocolName = recorder.lastProtocol
            if !wantsHTTP3 || protocolName == "h3" { break }
        }
        Out.row("protocol the system reports", protocolName.isEmpty ? "unknown" : protocolName)

        // The connection is still pooled by the session. Look at our own descriptors now.
        let own = scanner.scan(pid: getpid())
        let toPort443 = own.sockets.filter { $0.remote.port == 443 }
        Out.row("TCP sockets to port 443 (libproc)", toPort443.filter(\.isTCP).count)
        Out.row("UDP sockets to port 443 (libproc)", toPort443.filter { !$0.isTCP }.count)
        Out.row("user-space networking descriptors", own.channelCount)

        guard let watcher else { return }
        watcher.refresh()
        var providers = Tally<String>()
        for flow in watcher.snapshot()
            where flow.pid == getpid() && flow.removedAt == nil && flow.remote?.port == 443 {
            providers.add(flow.provider.isEmpty ? "(none)" : flow.provider)
        }
        Out.row("UNDOCUMENTED framework: our flows to port 443", providers.summary)
    }
}

/// Records the protocol name from the task metrics.
///
/// `@unchecked Sendable`: URLSession calls the delegate on its own queue while the command
/// reads the value from the main thread; both go through `lock`.
private final class ProtocolRecorder: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var name = ""

    var lastProtocol: String {
        lock.lock()
        defer { lock.unlock() }
        return name
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didFinishCollecting metrics: URLSessionTaskMetrics) {
        let reported = metrics.transactionMetrics.last?.networkProtocolName ?? ""
        lock.lock()
        name = reported
        lock.unlock()
    }
}
