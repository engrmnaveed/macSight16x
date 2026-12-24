// SPDX-License-Identifier: Apache-2.0

// Deliberate mistakes for the rule that Sight asks the network for nothing but what is named by its file and its reason
// (`NetworkRequestCheck` in Scripts/check-imports.swift). Each marked line says after `expect:` what the rule must find
// there, and after `but in` the only files that hold an exception where the line may stand, by name or by folder. The
// check reads this file as each file that holds an exception, and as others of the app, the filter, the helper and the
// packages, and fails unless it refuses exactly the lines that may not stand in the file it is read as.
// This file is never built or run: no target or package includes Scripts/. Unmarked lines must pass everywhere.

import AppKit
import AuthenticationServices // expect: module
import AVFoundation // expect: module
import AVKit // expect: module
import CFNetwork // expect: module
import CloudKit // expect: module
import CoreLocation // expect: module
import dnssd // expect: module
import Foundation
import GameKit // expect: module
import LinkPresentation // expect: module
import MapKit // expect: module
import MultipeerConnectivity // expect: module
import Network // expect: module, but in NetworkPathWatcher.swift, NetworkPathState.swift
import NetworkExtension // expect: module
import SafariServices // expect: module
import SightCore
@_exported import SightNet // expect: handed on
import Sparkle // expect: module, but in SightUpdates
import class StoreKit.AppStore // expect: module
import SwiftUI
import SystemConfiguration
import WeatherKit // expect: module
@preconcurrency import WebKit // expect: module

/// With `URLSession.shared`, `import Network`, `socket(…)` or `Data(contentsOf:)`: a comment is no code.
let names = ["URLSession.shared", "import Network", "socket(AF_INET, SOCK_STREAM, 0)", "Data(contentsOf: url)"]
let remote = URL(string: "https://list.example/versions.xml")

/// What asks, by its name.
final class Asker: NSObject, URLSessionDataDelegate { // expect: request
    let session = URLSession(configuration: .ephemeral) // expect: request
    var task: URLSessionDataTask? // expect: request
    var old: NSURLSession? // expect: request
    var older: NSURLConnection? // expect: request
    var oldest: NSURLDownload? // expect: request
    let page: WKWebView // expect: request
    let film: AVPlayer // expect: request
    let shared: NSPersistentCloudKitContainer // expect: request
    let port = SocketPort(remoteWithTCPPort: 80, host: "list.example") // expect: request
    let kept = URLCache(memoryCapacity: 0, diskCapacity: 0)
    let cookies = HTTPCookieStorage.shared

    func ask(_ url: URL) async throws {
        _ = try await URLSession.shared.data(from: url) // expect: request
        _ = try await Foundation.URLSession.shared.data(from: url) // expect: request
        let request = URLRequest(url: url) // expect: request
        print("\(NSURLRequest(url: url))") // expect: request
        NSMutableURLRequest(url: url).httpMethod = names[0] // expect: request
        URLProtocol.registerClass(Asker.self) // expect: request
        NSURLProtocol.registerClass(Asker.self) // expect: request
        _ = AVAsset(url: url).tracks // expect: request
        _ = AVURLAsset(url: url).tracks // expect: request
        AsyncImage(url: url) // expect: request
        NSApp.registerForRemoteNotifications() // expect: request
        _ = NSUbiquitousKeyValueStore.default // expect: request
    }

    func askInC(_ url: URL, _ request: CFHTTPMessage) { // expect: request
        _ = CFHTTPMessageCreateRequest(nil, "GET" as CFString, url as CFURL, kCFHTTPVersion1_1) // expect: request
        _ = CFReadStreamCreateForHTTPRequest(nil, request) // expect: request
        _ = CFWriteStreamOpen(nil) // expect: request
        _ = CFSocketCreate(nil, 0, 0, 0, 0, nil, nil) // expect: request
        CFStreamCreatePairWithSocketToHost(nil, names[0] as CFString, 80, nil, nil) // expect: request
        _ = CFHostCreateWithName(nil, names[0] as CFString) // expect: request
        _ = CFNetServiceGetTypeID() // expect: request
        Stream.getStreamsToHost(withName: names[0], port: 80, inputStream: nil, outputStream: nil) // expect: request
        _ = NetService(domain: names[0], type: names[1], name: names[2]) // expect: request
        _ = NSNetServiceBrowser() // expect: request
        _ = DNSServiceRefDeallocate // expect: request
        _ = SCNetworkReachabilityCreateWithName(nil, names[0]) // expect: request
        _ = SCNetworkConnectionStart(names[0], nil, true) // expect: request
        _ = SCNetworkInterfaceCopyAll()
    }
}

/// The Network framework, of which one file watches the path and one reads what the path says.
final class PathWatch {
    private let monitor = NWPathMonitor() // expect: request, but in NetworkPathWatcher.swift
    private let connection = NWConnection(host: "list.example", port: 443, using: .tls) // expect: request
    private let listener = try? NWListener(using: .tcp) // expect: request
    private let browser: NWBrowser? // expect: request
    private let isConnected: NetworkConnectivity

    init?(_ path: NWPath) { // expect: request, but in NetworkPathState.swift
        nw_path_monitor_start(path) // expect: request
        _ = Network.NWEndpoint.Host("list.example") // expect: request
        NetworkConnection(to: .hostPort(host: "list.example", port: 443)) { TLS() } // expect: request
        _ = try? NetworkListener { TLS() } // expect: request
        _ = NetworkBrowser(for: .bonjour(names[0])) // expect: request
        _ = NWParameters.tls // expect: request
        _ = NWProtocolTCP.Options() // expect: request
        _ = try? NWMulticastGroup(for: []) // expect: request
        let raw: NWEthernetChannel? // expect: request
    }
}

/// A socket made by hand, and a host looked up. Ours have the same names, as methods and as a case.
struct Sockets {
    enum Lookup {
        case socket(SocketRecord)
        case connect(SourceRequests)
    }

    func connect(_ requests: SourceRequests) {
        watcher.connect(requests)
        connect(after: requests)
    }

    func socket(of pid: Int32, descriptor: Int32) -> Lookup {
        calls.socket(of: pid, descriptor: descriptor)
    }

    // swiftformat:disable redundantBackticks
    func `fork`(_ lookup: Lookup) {
        if case let Lookup.socket(record) = lookup {
            calls.`fork`(record)
        }
    }

    func open(_ address: UnsafePointer<sockaddr>, _ hints: UnsafePointer<addrinfo>) {
        let descriptor = socket(AF_INET, SOCK_STREAM, 0) // expect: socket
        _ = connect(descriptor, address, 16) // expect: socket
        _ = connectx(descriptor, nil, 0, 0, nil, 0, nil, nil) // expect: socket
        _ = Darwin.socket(AF_INET, SOCK_DGRAM, 0) // expect: socket
        _ = Darwin.connect // expect: socket
        _ = `socket`(AF_INET, SOCK_STREAM, 0) // expect: socket
        _ = Kernel.socket(AF_INET, SOCK_STREAM, 0) // expect: socket
        _ = AppKit.connect(descriptor, address, 16) // expect: socket
        _ = Foundation.connectx(descriptor, nil, 0, 0, nil, 0, nil, nil) // expect: socket
        _ = Dispatch.sendto(descriptor, nil, 0, 0, address, 16) // expect: socket
        _ = SwiftUI.`sendmsg`(descriptor, nil, 0) // expect: socket
        _ = sendto(descriptor, nil, 0, 0, address, 16) // expect: socket
        _ = sendmsg(descriptor, nil, 0) // expect: socket
        _ = getipnodebyname(names[0], AF_INET, 0, nil) // expect: socket
        _ = getaddrinfo(names[0], names[1], hints, nil) // expect: socket
        _ = getnameinfo(address, 16, nil, 0, nil, 0, 0) // expect: socket
        _ = gethostbyname(names[0]) // expect: socket
        _ = res_query(names[0], 1, 1, nil, 0) // expect: socket
        _ = res_search(names[0], 1, 1, nil, 0) // expect: socket
        _ = res_send(nil, 0, nil, 0) // expect: socket
        _ = res_nquery(nil, names[0], 1, 1, nil, 0) // expect: socket
        _ = res_nsearch(nil, names[0], 1, 1, nil, 0) // expect: socket
        _ = res_nsend(nil, nil, 0, nil, 0) // expect: socket
        _ = Host(name: names[0]).addresses // expect: socket
        _ = Host.current().names // expect: socket
        let host: NSHost? // expect: socket
        let hosting: NSHostingController<SavedView>?
    }
}

/// A read that takes any address.
struct Reads {
    func read(_ url: URL) async throws {
        let list = try? Data(contentsOf: remote) // expect: any address
        let text = try String(contentsOf: url, encoding: .utf8) // expect: any address
        let made: Data = try .init(contentsOf: url) // expect: any address
        let old = NSDictionary(contentsOfURL: url) // expect: any address
        let tree = XMLParser( // expect: any address
            contentsOf: url
        )
        let image = NSImage(byReferencing: url) // expect: any address
        let page = try NSAttributedString(url: url, options: [:], documentAttributes: nil) // expect: any address
        let notes = NSMutableAttributedString(html: list, documentAttributes: nil) // expect: any address
        let styled = try NSAttributedString(data: list, options: [
            .documentType: NSAttributedString.DocumentType.html, // expect: any address
        ], documentAttributes: nil)
        let plain = try NSAttributedString(data: list, options: [.documentType: .plain], documentAttributes: nil)
        let answer = try JSONSerialization.jsonObject(with: InputStream(url: url)) // expect: any address
        let settings = PropertyListSerialization.propertyList(with: InputStream(data: list), format: nil)
        let picture = CGImageSourceCreateWithURL(url as CFURL, nil) // expect: any address
        let provider = CGDataProvider(url: url as CFURL) // expect: any address
        let paper = PDFDocument(url: url) // expect: any address
        let older = CGPDFDocument(url as CFURL) // expect: any address
        let kept = try String(contentsOfFile: names[0], encoding: .utf8)
    }

    /// Piece by piece. Much of ours has `lines` too.
    func pieces(_ url: URL, _ page: Page) async throws {
        for try await line in url.lines { // expect: any address
            names.append(contentsOf: [line])
            names.insert(contentsOf: page.lines, at: 0)
        }
        for try await line in page.address.lines { // expect: any address
            print(line)
        }
        for try await character in url.resourceBytes.characters { // expect: any address
            print(character)
        }
        let bytes: URL.AsyncBytes = url.resourceBytes // expect: any address
        let first = try await url.lines.first { !$0.isEmpty } // expect: any address
        let listURL = remote
        let every = listURL?.lines // expect: any address
        let made = URL(string: names[0])?.lines // expect: any address
        let ours = page.lines + page.curled.lines
    }

    /// As the file of the app's that reads its lists has it.
    func bytes(of name: String, _ type: String, in bundle: Bundle) -> [UInt8] {
        guard let url = bundle.url(forResource: name, withExtension: type),
              let data = try? Data(contentsOf: url) // expect: any address, but in ActivityContext.swift
        else { return [] }
        return [UInt8](data)
    }

    /// The same again, and with an address that no bundle gave.
    func again(of name: String, _ type: String, in bundle: Bundle) -> [UInt8] {
        guard let url = bundle.url(forResource: name, withExtension: type),
              let data = try? Data(contentsOf: url), // expect: any address
              let url = remote, let data = try? Data(contentsOf: url) // expect: any address
        else { return [] }
        return [UInt8](data)
    }
}

/// As the file of the app's that reads the notices has it, and with another address.
func notice(_ file: Notices.File) -> String? {
    let other = remote.flatMap { try? String(contentsOf: $0, encoding: .utf8) } // expect: any address
    return Bundle.main.url(forResource: file.rawValue, withExtension: nil)
        .flatMap { try? String(contentsOf: $0, encoding: .utf8) } // expect: any address, but in Notices+Bundle.swift
}

/// The person's browser, which goes where one of our two addresses names, and any other place it is sent to.
struct Links: View {
    @Environment(\.openURL) private var open // expect: another program
    let workspace = NSWorkspace.shared // expect: another program

    var body: some View {
        if let source = URL(string: SightProduct.repository) {
            Link(destination: source) { // expect: another program, but in GeneralSettingsView.swift
                Text(verbatim: names[0])
            }
        }
        if let source = URL(string: SightProduct.repository) {
            Link(destination: source) {} // expect: another program
        }
        if let source = remote {
            Link(destination: source) {} // expect: another program
        }
        if let source = URL(string: SightProduct.repository + names[0]) {
            Link(destination: source) {} // expect: another program
        }
        Link(names[0], destination: remote) // expect: another program
        SwiftUI.Link(names[0], destination: remote) // expect: another program
        Link<Label<Text, Image>>(destination: remote) { Text(verbatim: names[0]) } // expect: another program
        names.map(Link.init) // expect: another program
        HelpLink(destination: remote) // expect: another program
        ShareLink(item: remote) // expect: another program
        LineageLink(names[0])
            .environment(\.self, OpenURLAction { _ in .systemAction }) // expect: another program
    }

    static func openDownloadPage() {
        if let page = URL(string: SightProduct.downloadPage) {
            NSWorkspace.shared.open(page) // expect: another program, but in AppUpdates+App.swift
        }
        if let page = URL(string: SightProduct.downloadPage) {
            NSWorkspace.shared.open(page) // expect: another program
        }
        if let page = URL(string: names[0]) {
            NSWorkspace.shared.open(page) // expect: another program
        }
        NSWorkspace // expect: another program
            .shared
            .open([page], withApplicationAt: page, configuration: NSWorkspace.OpenConfiguration())
        NSWorkspace.shared.launchApplication(names[0]) // expect: another program
        NSWorkspace.open(.shared)(page) // expect: another program
        let held = NSWorkspace.shared.self // expect: another program
        NSPerformService(names[0], nil) // expect: another program
        LSOpenCFURLRef(page as CFURL, nil) // expect: another program
        NSSharingService(named: .composeEmail)?.perform(withItems: names) // expect: another program
    }

    func watch() {
        NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.didWakeNotification, object: nil)
        print(NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast)
        SMAppService.openSystemSettingsLoginItems()
    }
}

/// Another program, which would ask in Sight's place. A type of ours is called `Process` too, and colors come from the
/// system.
struct Programs {
    struct Process: Identifiable {
        let id: Int
        let name: String
    }

    let members: [Process]
    let few: [Process] = [Process(id: 1, name: "one")]
    let made: [Process] = [.init()] // expect: another program

    typealias Tool = Process // expect: another program

    final class Runner: Process { // expect: another program
        let names: [String] = []
    }

    func tool() -> Process { // expect: another program
        .init()
    }

    func start() throws {
        let tool = Process() // expect: another program
        let named: Process = .init() // expect: another program
        let kind = Process.self.init() // expect: another program
        Process.launchedProcess(launchPath: names[0], arguments: names) // expect: another program
        try Process.run(remote, arguments: names) // expect: another program
        let other: Foundation.Process? // expect: another program
        let old: NSTask? // expect: another program
        let rows: () -> [Programs.Process] = { [Process(id: 1, name: names[0])] }
        _ = posix_spawn(nil, names[0], nil, nil, nil, nil) // expect: another program
        _ = popen(names[0], names[1]) // expect: another program
        _ = system(names[0]) // expect: another program
        _ = Darwin.system // expect: another program
        _ = system(watching: names[0])
        _ = Color.system(names[0])
        _ = NameMarker.system(names[0], slot: .actor)
    }

    func become() {
        _ = fork() // expect: another program
        _ = vfork() // expect: another program
        _ = execl(names[0], names[1], nil) // expect: another program
        _ = execle(names[0], names[1], nil, nil) // expect: another program
        _ = execlp(names[0], names[1], nil) // expect: another program
        _ = execv(names[0], nil) // expect: another program
        _ = execve(names[0], nil, nil) // expect: another program
        _ = execvp(names[0], nil) // expect: another program
        _ = execvP(names[0], names[1], nil) // expect: another program
    }

    func becomeByAModule() {
        _ = Darwin.fork() // expect: another program
        _ = Darwin.vfork() // expect: another program
        _ = AppKit.execl(names[0], names[1], nil) // expect: another program
        _ = AppKit.execle(names[0], names[1], nil, nil) // expect: another program
        _ = AppKit.execlp(names[0], names[1], nil) // expect: another program
        _ = Foundation.execv(names[0], nil) // expect: another program
        _ = Foundation.execve(names[0], nil, nil) // expect: another program
        _ = Foundation.execvp(names[0], nil) // expect: another program
        _ = Foundation.execvP(names[0], names[1], nil) // expect: another program
        _ = AppKit.system(names[0]) // expect: another program
    }

    func script() throws {
        NSAppleEventDescriptor.currentProcess().sendEvent(options: [], timeout: 1) // expect: another program
        NSAppleScript(source: names[0])?.executeAndReturnError(nil) // expect: another program
        OSAScript(source: names[0]).executeAndReturnError(nil) // expect: another program
        try NSUserAppleScriptTask(url: remote).execute(withAppleEvent: nil) // expect: another program
        try NSUserAutomatorTask(url: remote).execute(withInput: nil) // expect: another program
        try NSUserScriptTask(url: remote).execute() // expect: another program
        try NSUserUnixTask(url: remote).execute(withArguments: names) // expect: another program
    }
}

/// What to call or to make, found by its name. Two files read this Mac so, as they have it here, each in its own
/// library and once.
let power: ReportFunctions? = {
    guard let library = dlopen("/usr/lib/libIOReport.dylib", RTLD_NOW) // expect: by name, but in ReportLibrary.swift
    else { return nil }
    return ReportFunctions { dlsym(library, $0) } // expect: by name, but in ReportLibrary.swift
}()

let temperatures: HIDFunctions? = {
    guard let library =
        dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_NOW) // expect: by name, but in Temperature
    else { return nil }
    return HIDFunctions { dlsym(library, $0) } // expect: by name, but in Temperature
}()

/// The same with another library, and a second time.
let page: ReportFunctions? = {
    guard let library = dlopen("/usr/lib/libcurl.4.dylib", RTLD_NOW) // expect: by name
    else { return nil }
    return ReportFunctions { dlsym(library, $0) } // expect: by name
}()

let again: ReportFunctions? = {
    guard let library = dlopen("/usr/lib/libIOReport.dylib", RTLD_NOW) // expect: by name
    else { return nil }
    return ReportFunctions { dlsym(library, $0) } // expect: by name
}()

@_silgen_name("connect") // expect: by name
func reach(_ descriptor: Int32, _ address: UnsafePointer<sockaddr>, _ length: UInt32) -> Int32

@_extern(c, "socket") // expect: by name
func made(_ domain: Int32, _ type: Int32, _ protocol: Int32) -> Int32

let session = NSClassFromString("NSURLSession") // expect: by name
