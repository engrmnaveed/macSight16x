// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightExplain
import Testing

/// What an input that holds a name, a host or an address prints as.
struct PlaceholderPrintingTests {
    /// An input of the kind the protocol is for, holding a name it must never print.
    struct Holder: PlaceholderPrinting, Equatable {
        static let placeholder = "<holder>"
        let name: ObservedString
    }

    static let secret = "do-not-print.example.com"

    @Test func `printing it gives the placeholder, however it is printed`() {
        let holder = Holder(name: ObservedString(Self.secret))
        var dumped = ""
        dump(holder, to: &dumped)
        let printed = [
            "\(holder)",
            String(describing: holder),
            String(reflecting: holder),
            holder.description,
            holder.debugDescription,
        ]
        for output in printed {
            #expect(output == "<holder>")
        }
        #expect(!dumped.contains(Self.secret))
        #expect(Mirror(reflecting: holder).children.isEmpty)
    }

    @Test func `printing something that holds it never shows the text`() {
        let holder = Holder(name: ObservedString(Self.secret))
        let holders: [Any] = [[holder], ["name": holder], Optional(holder) as Any, Observed.known(holder)]
        for outer in holders {
            var dumped = ""
            dump(outer, to: &dumped)
            #expect(!"\(outer)".contains(Self.secret))
            #expect(!String(reflecting: outer).contains(Self.secret))
            #expect(!dumped.contains(Self.secret))
        }
    }
}
