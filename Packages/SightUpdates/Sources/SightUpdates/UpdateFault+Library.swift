// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightExplain
import Sparkle

/// How far the library is with a check or an update.
enum UpdatePhase: Sendable, Hashable, CaseIterable {
    case checking, downloading, unpacking, installing
}

extension UpdateFault {
    /// What a person can be told of an error of the library, or `nil` where it is none: nothing newer was found, or the
    /// update was stopped.
    ///
    /// The library's own words are not shown. They can hold an address, and are not written for this app.
    init?(_ error: any Error, during phase: UpdatePhase) {
        let codes = Self.codes(of: error)
        guard !codes.contains(where: Self.areNoFault.contains) else { return nil }
        let isNotSigned = codes.contains(where: Self.sayNotSigned.contains)
        self = switch phase {
        case .checking: isNotSigned ? .listNotSigned : .noAnswer
        case .downloading: .downloadFailed
        case .unpacking, .installing: isNotSigned ? .downloadNotSigned : .installFailed
        }
    }

    private static let areNoFault: Set<Int> = Set([
        SUError.noUpdateError, .installationCanceledError, .installationAuthorizeLaterError,
    ].map { Int($0.rawValue) })

    private static let sayNotSigned: Set<Int> = Set([
        SUError.signatureError, .validationError,
    ].map { Int($0.rawValue) })

    /// The library's codes in an error and in what lies under it. The library names what happened on the outside and
    /// why on the inside: a list that can't be read, because its signature is wrong.
    private static func codes(of error: any Error) -> [Int] {
        var codes: [Int] = []
        var next: NSError? = error as NSError
        while let current = next, codes.count < deepest {
            codes.append(current.domain == SUSparkleErrorDomain ? current.code : 0)
            next = current.userInfo[NSUnderlyingErrorKey] as? NSError
        }
        return codes
    }

    /// How many errors inside one another are looked at.
    private static let deepest = 8
}
