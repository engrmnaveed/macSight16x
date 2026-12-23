// SPDX-License-Identifier: Apache-2.0

import SightCore

public extension ConnectionActivity {
    /// Whether this was the first time Sight saw a destination contacted ("new": copy guide §2 and §3).
    ///
    /// "First" means the first time Sight saw it, not the first time ever, so history Sight does not have makes the
    /// answer unknown rather than yes.
    struct FirstContact: Sendable, Equatable {
        /// Whether Sight had not seen this actor contact the destination before.
        public let forActor: Observed<Bool>

        /// Whether Sight had not seen any actor on this Mac contact the destination before.
        public let forMac: Observed<Bool>

        /// Makes a first contact, or refuses one for the Mac that is not one for the actor.
        public init(forActor: Observed<Bool>, forMac: Observed<Bool>) throws(InputRefusal) {
            guard forMac != .known(true) || forActor != .known(false) else { throw .macContactWithoutActorContact }
            self.forActor = forActor
            self.forMac = forMac
        }

        private init() {
            forActor = .unknown(.notReported)
            forMac = .unknown(.notReported)
        }

        /// Nothing known of a first contact.
        static let notKnown = FirstContact()
    }
}

extension ConnectionActivity {
    /// The first contact as a line, a card or the inspector may tell it: the record's, and nothing known for another
    /// account's connection, whatever its record says. Such a connection is there to be seen and no more
    /// (`../decisions.md` #62 a): it has no "New" mark, no "Seen before" and no time, and a field that must say
    /// something says "Not known".
    var shownFirstContact: FirstContact {
        subject.account == .person ? firstContact : .notKnown
    }
}
