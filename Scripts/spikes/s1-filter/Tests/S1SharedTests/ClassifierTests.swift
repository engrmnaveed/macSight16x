// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
@testable import S1Shared
import Testing

/// Observed values sorted into fixed cases.
struct ClassifierTests {
    @Test(arguments: [
        ([127, 0, 0, 1], AddressClass.loopback), ([127, 9, 9, 9], .loopback), ([10, 1, 2, 3], .privateNetwork),
        ([172, 16, 0, 1], .privateNetwork), ([172, 31, 255, 1], .privateNetwork), ([172, 32, 0, 1], .publicNetwork),
        ([192, 168, 1, 1], .privateNetwork), ([100, 64, 0, 1], .privateNetwork), ([100, 128, 0, 1], .publicNetwork),
        ([169, 254, 3, 4], .linkLocal), ([224, 0, 0, 251], .multicastOrBroadcast),
        ([255, 255, 255, 255], .multicastOrBroadcast), ([0, 0, 0, 0], .unspecified), ([203, 0, 113, 7], .publicNetwork),
    ] as [([UInt8], AddressClass)])
    func `IPv4 addresses are classed`(bytes: [UInt8], expected: AddressClass) {
        #expect(AddressClassifier.ipv4(Data(bytes)) == expected)
    }

    @Test(arguments: [
        ("::1", AddressClass.loopback), ("::", .unspecified), ("fe80::1", .linkLocal), ("febf::1", .linkLocal),
        ("fec0::1", .publicNetwork), ("fd00::1", .privateNetwork), ("fc00::1", .privateNetwork),
        ("ff02::fb", .multicastOrBroadcast), ("2001:db8::1", .publicNetwork), ("::ffff:127.0.0.1", .loopback),
        ("::ffff:10.0.0.1", .privateNetwork), ("::2", .publicNetwork),
        // Mapped IPv4 means all of ten zero bytes and two 0xFF bytes: change any one and it is an IPv6 address.
        ("::ff00:7f00:1", .publicNetwork), ("::1:ffff:7f00:1", .publicNetwork), ("::fffe:7f00:1", .publicNetwork),
        ("1::ffff:7f00:1", .publicNetwork),
    ])
    func `IPv6 addresses are classed`(text: String, expected: AddressClass) throws {
        var address = in6_addr()
        try #require(inet_pton(AF_INET6, text, &address) == 1)
        let bytes = withUnsafeBytes(of: address) { Data($0) }
        #expect(AddressClassifier.ipv6(bytes) == expected)
    }

    @Test func `an address of the wrong length is another kind of endpoint`() {
        #expect(AddressClassifier.ipv4(Data([1, 2, 3])) == .otherEndpoint)
        #expect(AddressClassifier.ipv6(Data(repeating: 0, count: 15)) == .otherEndpoint)
    }

    @Test(arguments: [
        (UInt16(0), PortClass.none), (53, .dns), (80, .http), (443, .https), (853, .dnsOverTLS),
        (LabFixed.port, .lab), (8443, .other),
    ])
    func `ports are classed`(port: UInt16, expected: PortClass) {
        #expect(PortClassifier.classify(port) == expected)
    }

    @Test(arguments: [
        NameCase(nil, .absent, .zero),
        NameCase("", .empty, .zero),
        NameCase("example.com", .name, .upTo15, .systemResolverName),
        NameCase("example.net", .name, .upTo15, .socketName),
        NameCase("example.org", .name, .upTo15, .ownResolverName),
        NameCase("Example.com", .name, .upTo15),
        NameCase("www.example.com", .name, .upTo15),
        NameCase("203.0.113.7", .ipLiteral, .upTo15),
        NameCase("2001:db8::1", .ipLiteral, .upTo15),
        NameCase("fe80::1%en0", .ipLiteral, .upTo15),
        NameCase("1.2.3", .name, .upTo15),
        NameCase("1.2.3.256", .name, .upTo15),
        NameCase("01.2.3.4", .name, .upTo15),
        NameCase(String(repeating: "a", count: 16), .name, .upTo31),
        NameCase(String(repeating: "a", count: 253), .name, .upTo253),
        NameCase(String(repeating: "a", count: 254), .name, .over253),
        // A name of the longest length DNS allows is read, and one byte more is not: these colons are an address
        // when read, and a name, unread, when not.
        NameCase(String(repeating: ":", count: 253), .ipLiteral, .upTo253),
        NameCase(String(repeating: ":", count: 254), .name, .over253),
        // Two colons make an IPv6 address, one does not.
        NameCase("::", .ipLiteral, .upTo15),
        NameCase("ab:cd", .name, .upTo15),
        NameCase(":", .name, .upTo15),
    ])
    func `host names are measured and compared, never kept`(test: NameCase) {
        #expect(HostnameReader.facts(of: test.name) == test.expected)
    }

    @Test func `family and transport come from the system's numbers`() {
        #expect(SocketClassifier.family(AF_INET) == .ipv4)
        #expect(SocketClassifier.family(AF_INET6) == .ipv6)
        #expect(SocketClassifier.family(AF_UNIX) == .other)
        #expect(SocketClassifier.transport(IPPROTO_TCP) == .tcp)
        #expect(SocketClassifier.transport(IPPROTO_UDP) == .udp)
        #expect(SocketClassifier.transport(IPPROTO_ICMP) == .other)
    }

    @Test(arguments: [
        ("/Applications/Safari.app/Contents/MacOS/Safari", PathBucket.safari),
        ("/System/Volumes/Preboot/Cryptexes/App/System/Applications/Safari.app/Contents/MacOS/Safari", .safari),
        (
            "/System/Library/Frameworks/WebKit.framework/Versions/A/XPCServices/com.apple.WebKit.Networking.xpc",
            .webKit
        ),
        // The hypothesis of ruling D2 (Verify): WebKit's processes, wherever the framework lives. These paths are
        // made up in the general forms a cryptex or a staged copy would give, not taken from any Mac.
        (
            "/System/Volumes/Preboot/Cryptexes/App/System/Library/Frameworks/WebKit.framework/Versions/A/"
                + "XPCServices/com.apple.WebKit.Networking.xpc/Contents/MacOS/com.apple.WebKit.Networking",
            .webKit
        ),
        ("/System/Cryptexes/OS/System/Library/Frameworks/WebKit.framework/Versions/A/WebKit", .webKit),
        ("/System/Library/StagedFrameworks/Example/WebKit.framework/Versions/A/WebKit", .webKit),
        ("/System/Library/Frameworks/WebKitLegacy.framework/Versions/A/WebKitLegacy", .otherApple),
        ("/System/Library/Frameworks/WebKit.framework", .otherApple),
        ("/System/Library/ExtensionKit/Extensions/com.apple.WebKit.Networking", .otherApple),
        ("/Applications/Firefox.app/Contents/MacOS/firefox", .firefox),
        ("/Applications/Google Chrome.app/Contents/Frameworks/Helpers/Google Chrome Helper", .chrome),
        ("/usr/sbin/mDNSResponder", .mDNSResponder),
        ("/usr/sbin/mDNSResponderHelper", .mDNSResponderHelper),
        ("/usr/sbin/mDNSResponderHelper2", .otherApple),
        ("/usr/bin/curl", .curl),
        ("/usr/bin/curl-config", .otherApple),
        ("/usr/bin/networkQuality", .networkQuality),
        ("/Library/Developer/CommandLineTools/usr/libexec/git-core/git-remote-https", .git),
        ("/System/Library/PrivateFrameworks/Example.framework/example", .otherApple),
        ("/usr/local/bin/tool", .other),
        ("/Applications/Safari.app.evil/x", .other),
        ("/Users/someone/bin/curl", .other),
        ("", .other),
    ])
    func `paths are put in buckets by fixed prefixes`(path: String, expected: PathBucket) {
        let bytes = Array(path.utf8)
        let bucket = bytes.withUnsafeBufferPointer { PathBucket.classify($0) }
        #expect(bucket == expected)
    }

    @Test(arguments: [
        ShapeCase("/usr/libexec/com.apple.WebKit.Networking", PathShapes()),
        ShapeCase("/Applications/Example.app/Contents/Frameworks/WebKit.framework/x", PathShapes()),
        ShapeCase("/System/Library/PrivateFrameworks/Example.framework/example", PathShapes(underSystem: true)),
        ShapeCase(
            "/System/Library/Frameworks/WebKit.framework/Versions/A/XPCServices/com.apple.WebKit.Networking.xpc/"
                + "Contents/MacOS/com.apple.WebKit.Networking",
            PathShapes(underSystem: true, webKitFramework: true, webKitProcessName: true)
        ),
        ShapeCase(
            "/System/Volumes/Preboot/Cryptexes/App/System/Library/ExtensionKit/com.apple.WebKit.GPU",
            PathShapes(underSystem: true, cryptexes: true, webKitProcessName: true)
        ),
        ShapeCase(
            "/System/Volumes/Preboot/Cryptexes/OS/System/Library/Frameworks/WebKit.framework/WebKit",
            PathShapes(underSystem: true, webKitFramework: true, cryptexes: true)
        ),
        // The last component, not an earlier one, is what is compared with the process name's prefix.
        ShapeCase("/System/Library/com.apple.WebKit.Networking/helper", PathShapes(underSystem: true)),
        ShapeCase("/System/Library/com.apple.WebKit.", PathShapes(underSystem: true, webKitProcessName: true)),
        ShapeCase("/System/Library/com.apple.WebKit", PathShapes(underSystem: true)),
        ShapeCase("/System/Library/Cryptexes", PathShapes(underSystem: true)),
        ShapeCase("/System/", PathShapes(underSystem: true)),
        ShapeCase("/System", PathShapes()),
        ShapeCase("", PathShapes()),
    ])
    func `a path under /System/ is given three shapes by fixed text, and no other path is`(test: ShapeCase) {
        let bytes = Array(test.path.utf8)
        let shapes = bytes.withUnsafeBufferPointer { PathShapes.of($0) }
        #expect(shapes == test.expected)
        let found = bytes.withUnsafeBufferPointer { PathClass.of($0) }
        #expect(found.shapes == test.expected)
        #expect(found.bucket == bytes.withUnsafeBufferPointer { PathBucket.classify($0) })
    }

    @Test func `finding text in a path reads only within its bounds`() {
        let text = "/WebKit.framework/"
        for path in [
            "",
            "/",
            "/WebKit.framework",
            "/WebKit.framework/",
            "a/WebKit.framework/",
            "//WebKit.framework//",
        ] {
            let bytes = Array(path.utf8)
            let found = bytes.withUnsafeBufferPointer { PathText.contains(text.utf8, in: $0) }
            #expect(found == path.contains(text), "\(path)")
        }
        // A path that ends partway through the text, read from a buffer that holds more: only the path's bytes count.
        let held = Array("/System/WebKit.frame".utf8) + Array("work/".utf8)
        let found = held.withUnsafeBufferPointer { buffer in
            PathText.contains(text.utf8, in: UnsafeBufferPointer(rebasing: buffer[0 ..< 20]))
        }
        #expect(!found)
    }

    @Test func `every bucket has its own place in a report's arrays`() {
        let places = PathBucket.allCases.map(\.index)
        #expect(places == Array(0 ..< PathBucket.allCases.count))
    }
}

/// A host name and what the reader must make of it.
struct NameCase: Sendable, CustomTestStringConvertible {
    let name: String?
    let expected: HostnameFacts

    init(_ name: String?, _ shape: HostnameShape, _ length: NameLength, _ lab: LabName = .none) {
        self.name = name
        expected = HostnameFacts(shape: shape, length: length, lab: lab)
    }

    var testDescription: String {
        name.map { String($0.prefix(24)) } ?? "no name"
    }
}

/// A path and the shapes it must be given.
struct ShapeCase: Sendable, CustomTestStringConvertible {
    let path: String
    let expected: PathShapes

    init(_ path: String, _ expected: PathShapes) {
        self.path = path
        self.expected = expected
    }

    var testDescription: String {
        String(path.suffix(40))
    }
}
