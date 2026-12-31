// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightVitals
import Testing

struct ProcessLocationTests {
    @Test func `a cut path stays out even when its last scalar left room`() {
        let root = "/usr/libexec/"
        let path = root + String(repeating: "a", count: 4093 - root.utf8.count)
        let cut = ObservedString(path + "\u{1F34E}")
        #expect(cut.isTruncated)
        #expect(cut.untrusted.utf8.count == 4093)
        #expect(ProcessLocation(cut) == .other)
        #expect(ProcessLocation(ObservedString(path + "a")) == .service)
    }

    @Test func `writable trees end at a slash byte`() {
        for folder in [
            "/System/Library/Caches", "/System/Library/Assets", "/System/Library/AssetsV2",
            "/System/Library/PreinstalledAssets", "/System/Library/PreinstalledAssetsV2",
            "/System/Library/Speech", "/System/Library/CoreServices/CoreTypes.bundle/Contents/Library",
            "/usr/libexec/cups",
        ] {
            #expect(ProcessLocation(ObservedString(folder)) == .other)
            #expect(ProcessLocation(ObservedString(folder + "/\u{301}child/tool")) == .other)
            #expect(ProcessLocation(ObservedString(folder + "X/child/tool")) == .service)
        }
    }

    @Test func `only whole paths under the exact roots qualify`() {
        for path in [
            "usr/libexec/a", "//usr/libexec/a", "/usr/libexec/", "/usr/libexec//a", "/usr/libexec/./a",
            "/usr/libexec/../local/a", "/usr/libexec/a/.", "/usr/libexec/a/..", "/usr/libexec/a\0b",
            "/usr/libexec\u{301}/a", "/usr/libexecX/a", "/System/LibraryX/a", "/system/Library/a",
            "/System/Volumes/Data/System/Library/a", "/bin/zsh", "/usr/bin/tool", "/usr/local/bin/tool",
        ] {
            #expect(ProcessLocation(ObservedString(path)) == .other)
        }
        let prefix = "/usr/libexec/"
        let full = prefix + String(repeating: "a", count: ObservedString.byteLimit - prefix.utf8.count - 1)
        #expect(ProcessLocation(ObservedString(full)) == .other)
        #expect(ProcessLocation(ObservedString(full + "ab")) == .other)
        #expect(ProcessLocation(ObservedString(prefix + "\u{301}a")) == .service)
    }
}
