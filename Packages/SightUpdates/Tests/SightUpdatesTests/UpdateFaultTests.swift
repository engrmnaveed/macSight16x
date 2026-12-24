// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightExplain
@testable import SightUpdates
import Sparkle
import Testing

/// What a person is told of each error of the library.
struct UpdateFaultTests {
    /// An error as the library makes one, with what lies under it.
    private static func error(_ codes: SUError...) -> NSError {
        codes.reversed().reduce(nil as NSError?) { inner, code in
            NSError(
                domain: SUSparkleErrorDomain, code: Int(code.rawValue),
                userInfo: inner.map { [NSUnderlyingErrorKey: $0] } ?? [:]
            )
        } ?? NSError(domain: SUSparkleErrorDomain, code: 0)
    }

    @Test func `nothing newer and a stopped update are no fault`() {
        for phase in UpdatePhase.allCases {
            #expect(UpdateFault(Self.error(.noUpdateError), during: phase) == nil)
            #expect(UpdateFault(Self.error(.installationCanceledError), during: phase) == nil)
            #expect(UpdateFault(Self.error(.installationAuthorizeLaterError), during: phase) == nil)
        }
    }

    @Test func `a check fails with no answer, or with one that Sight's key did not sign`() {
        for code in [SUError.downloadError, .appcastError, .appcastParseError, .runningFromDiskImageError] {
            #expect(UpdateFault(Self.error(code), during: .checking) == .noAnswer)
        }
        #expect(UpdateFault(URLError(.notConnectedToInternet), during: .checking) == .noAnswer)
        #expect(UpdateFault(Self.error(.appcastParseError, .validationError), during: .checking) == .listNotSigned)
    }

    @Test func `an update fails by where it was`() {
        #expect(UpdateFault(Self.error(.downloadError), during: .downloading) == .downloadFailed)
        #expect(UpdateFault(URLError(.networkConnectionLost), during: .downloading) == .downloadFailed)
        #expect(UpdateFault(Self.error(.unarchivingError), during: .unpacking) == .installFailed)
        #expect(UpdateFault(Self.error(.signatureError), during: .unpacking) == .downloadNotSigned)
        #expect(UpdateFault(Self.error(.unarchivingError, .validationError), during: .unpacking) == .downloadNotSigned)
        #expect(UpdateFault(Self.error(.validationError), during: .installing) == .downloadNotSigned)
        #expect(UpdateFault(Self.error(.installationError), during: .installing) == .installFailed)
        #expect(UpdateFault(Self.error(.relaunchError), during: .installing) == .installFailed)
    }

    /// Another program's error can have the same number.
    @Test func `the numbers count in the library's own errors alone`() {
        let other = NSError(domain: "elsewhere", code: Int(SUError.noUpdateError.rawValue))
        #expect(UpdateFault(other, during: .checking) == .noAnswer)
        let signature = NSError(domain: "elsewhere", code: Int(SUError.signatureError.rawValue))
        #expect(UpdateFault(signature, during: .unpacking) == .installFailed)
    }
}
