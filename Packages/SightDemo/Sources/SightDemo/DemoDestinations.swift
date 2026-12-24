// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightExplain
import SightNet
import SightPolicy

/// Where a sample connection went, as the timeline's inputs say it (`DemoActivity`): what the demo's knowledge base
/// says of its far end and of the name that came with it.
///
/// Only a name tied to the address is looked up, and a service it names is stated through that name
/// (`Destination.init(recognized:host:in:claim:)`). A name the program supplied is never looked up and is carried
/// beside the destination as a claim (policy-engine §3.1). An address of this Mac reads as this Mac whatever the name,
/// with no service named for its port, since the knowledge base names none.
struct DemoDestinations {
    let knowledgeBase: DestinationKnowledgeBase

    /// What an input holds of a connection's far end.
    struct FarEnd {
        let destination: Destination
        let remote: Observed<Endpoint>
        let firstContact: ConnectionActivity.FirstContact
    }

    /// What an input holds of a record's far end: where it went, its address and port, and the first contact the tables
    /// state; or, when it is not kept, nothing at all, whatever the record says (decision 98). The only ones the demo
    /// does not keep are a browser's, which the actors' table says (`ActorRow.isBrowser`).
    func farEnd(
        of record: ObservedConnection,
        isKept: Bool,
        isFirstContact: Observed<Bool>
    ) throws(DemoActivityRefusal) -> FarEnd {
        let destination = isKept ? try destination(of: record) : .ofBrowser
        let answer = isKept ? isFirstContact : .unknown(.notReported)
        do throws(InputRefusal) {
            return try FarEnd(
                destination: destination,
                remote: isKept ? record.remote : .unknown(.notReported),
                firstContact: ConnectionActivity.FirstContact(forActor: answer, forMac: answer)
            )
        } catch {
            throw .input(error)
        }
    }

    /// The destination of a record, or a refusal when it has no far end. One with no name says why as the record does.
    func destination(of record: ObservedConnection) throws(DemoActivityRefusal) -> Destination {
        guard case let .known(remote) = record.remote else { throw .incompleteRecord }
        do throws(InputRefusal) {
            let names = try Names(record.hostName)
            let (bound, claim) = (names.bound, names.claim)
            var nameUnknown = UnknownReason.notReported
            if case let .unknown(reason) = record.hostName {
                nameUnknown = reason
            }
            let address = Destination(
                naming: .address(remote.address, nameUnknown: nameUnknown),
                claim: claim,
                category: nil,
                ownerKnown: false
            )
            guard case let .known(direction) = record.direction else { return address }
            switch knowledgeBase.lookUp(farEnd: remote.address, name: names.boundText, direction: direction) {
            case .thisMacOnly:
                return Destination(
                    naming: .thisMac(name: nil, port: .known(remote.port)),
                    claim: claim,
                    category: nil,
                    ownerKnown: false
                )
            case let .service(match):
                guard let bound else { return address }
                return try Destination(recognized: match, host: bound, in: knowledgeBase, claim: claim)
            case .notRecognized:
                guard let bound else { return address }
                return Destination(naming: .host(bound), claim: claim, category: nil, ownerKnown: false)
            case .bareAddress, .notAHostName:
                return address
            }
        } catch {
            throw .input(error)
        }
    }

    /// The name that came with a connection: tied to the address, as text and as a bound name, or supplied by the
    /// program, as a claim. A name that is not a host name is neither.
    private struct Names {
        var bound: Destination.BoundName?
        var boundText: ObservedString?
        var claim: Destination.ClaimedName?

        init(_ hostName: Observed<ObservedHostName>) throws(InputRefusal) {
            guard case let .known(name) = hostName, let host = HostName(name.name) else { return }
            if NameBinding(name.source) == .bound {
                bound = try Destination.BoundName(host: host, source: name.source)
                boundText = name.name
            } else {
                claim = try Destination.ClaimedName(host: host, source: name.source, mayBeCover: false)
            }
        }
    }
}
