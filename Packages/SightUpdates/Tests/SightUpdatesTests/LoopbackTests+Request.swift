// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
@testable import SightUpdates
import Testing

/// The library itself, with the settings a release has, against a server on this Mac and no other. One test after the
/// other, since the library works with stores that the whole process shares.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(5)))
enum LoopbackTests {
    /// How long nothing may come before a test says that nothing comes. A slow Mac makes such a test weaker, never
    /// wrong, and other tests show that a request does come from the same app.
    static let quiet = Duration.seconds(2)
}

extension LoopbackTests {
    /// What a request says. `UpdateText.whatACheckSends` promises it to the person: "A check says which version of
    /// Sight you have, and nothing else about this Mac."
    @MainActor
    struct Requests {
        /// The whole of a request, header by header. A line that is not here would be something nobody was told of.
        private static func whole(_ address: URL, accepts: String) -> [String] {
            [
                "Accept-Encoding: gzip, deflate",
                "Accept-Language: en",
                "Accept: \(accepts)",
                "Connection: keep-alive",
                "Host: \(address.host() ?? ""):\(address.port ?? 0)",
                "User-Agent: \(SightProduct.name)/1.0.0",
            ]
        }

        private static let list = "application/rss+xml,*/*;q=0.1"

        /// Values that somebody else wrote into the app's preferences, against each phrase of the sentence.
        private static let hostile: [String: Any] = [
            "SUSendProfileInfo": true, "SUEnableSystemProfiling": true, "SUFeedURL": "http://127.0.0.1:9/other.xml",
            "SULastProfileSubmissionDate": Date(timeIntervalSince1970: 0),
        ]

        @Test(arguments: [true, false])
        func `a check says which version of Sight asks and nothing about this Mac`(isAutomatic: Bool) async throws {
            try await withMadeUpApp(.same, isAutomatic: isAutomatic, preferences: Self.hostile) { app, server in
                app.updater.start()
                if isAutomatic {
                    try await app.end()
                } else {
                    try await app.check()
                }
                #expect(server.requests.count == 1)
                let request = try #require(server.requests.first)
                #expect(request.line == "GET /updates.xml HTTP/1.1")
                #expect(request.headers.sorted() == Self.whole(app.address, accepts: Self.list))
            }
        }

        /// A server can mark a Mac with a cookie, and without one by the marks of an answer that is kept. The second
        /// request is the one that would carry them back.
        @Test func `a second check says the same, whatever the server gave with the first`() async throws {
            let marks = [
                "Set-Cookie: who=this-mac; Max-Age=86400; Path=/", "ETag: \"this-mac\"",
                "Last-Modified: Thu, 24 Dec 2026 10:00:00 GMT", "Cache-Control: max-age=0, must-revalidate",
            ]
            let marking = MadeUpAnswers { .init(headers: marks, body: $0.same) }
            try await withMadeUpApp(marking) { app, server in
                app.updater.start()
                try await app.check()
                try await app.check()
                #expect(server.requests.count == 2)
                #expect(server.requests.first == server.requests.last)
                #expect(server.requests.last?.headers.sorted() == Self.whole(app.address, accepts: Self.list))
                #expect(HTTPCookieStorage.shared.cookies(for: app.address)?.isEmpty != false)
                #expect(URLCache.shared.cachedResponse(for: URLRequest(url: app.address)) == nil)
            }
        }

        /// A new version is fetched from a server that can be another one, and that one hears no more.
        @Test func `fetching a new version says the same`() async throws {
            try await withMadeUpApp(.newer) { app, server in
                app.updater.start()
                try await app.find()
                app.updater.download()
                while server.requests.count < 2 {
                    try await Task.sleep(for: .milliseconds(10))
                }
                #expect(server.requests.last?.line == "GET /new.dmg HTTP/1.1")
                #expect(server.requests.last?.headers.sorted() == Self.whole(app.address, accepts: "*/*"))
                app.updater.cancel()
                try await app.end()
                #expect(!app.hasDownloads)
            }
        }
    }
}
