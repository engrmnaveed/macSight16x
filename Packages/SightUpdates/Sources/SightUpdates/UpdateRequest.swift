// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain

/// What a request for the list of versions, or for a new version, says about this Mac: which version of Sight asks, and
/// nothing else (docs/engineering/views.md §19.2). `UpdateRequestTests` holds the whole request.
enum UpdateRequest {
    /// Who asks: the app's name and version, and nothing of the library, the system or the Mac.
    static func userAgent(_ version: UpdateVersion) -> String {
        "\(SightProduct.name)/\(version.text)"
    }

    /// One language for everybody. Without it the system sends the languages this Mac is set to.
    static let headers = ["Accept-Language": "en"]

    /// Leaves a server nothing to know this Mac by: no cookie is taken or sent, and no answer is kept, whose mark
    /// (`ETag`, `Last-Modified`) could go back with the next request.
    ///
    /// The library asks through the system's shared stores and has no setting for them, so this is said to the stores
    /// themselves, and holds for the whole app. Nothing in Sight needs a cookie or a kept answer.
    static func keepNothing(from address: URL) {
        let cookies = HTTPCookieStorage.shared
        cookies.cookieAcceptPolicy = .never
        for cookie in cookies.cookies(for: address) ?? [] {
            cookies.deleteCookie(cookie)
        }
        URLCache.shared = URLCache(memoryCapacity: 0, diskCapacity: 0)
    }
}
