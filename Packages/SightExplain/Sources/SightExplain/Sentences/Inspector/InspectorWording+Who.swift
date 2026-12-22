// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore

/// The facts of Who (B10): the actor, its session, and the process with its signature and what started it.
extension InspectorWording {
    /// The fields of Who. For another account's connection, whose it is and nothing else: no program, path, signer or
    /// parent, since the inspection has none (`../decisions.md` #62 a).
    var who: [InspectorField] {
        guard !isAnotherAccounts else {
            return [InspectorField(.actor, .init(RowKey.anotherAccount.text()))]
        }
        return [InspectorField(.actor, actor)]
            + [inspection.session.map { InspectorField(.session, session($0)) }].compactMap(\.self)
            + [
                InspectorField(.process, path),
                InspectorField(.pid, maker.map { .init(processID($0)) } ?? .notKnown()),
                InspectorField(.signedBy, signer),
                InspectorField(.parentChain, parentChain),
            ]
    }

    /// The actor as every row names it.
    private var actor: InspectorField.Line {
        .init(ConnectionWording(burst: burst, context: context).actor(atStart: true))
    }

    /// The session's project and start: "acme-api · started 9:12 AM", with the day when it is not today.
    private func session(_ session: Observed<SessionStart>) -> InspectorField.Line {
        guard case let .known(session) = session, let start = moment(session.start) else { return .notKnown() }
        guard case let .known(project) = session.project,
              let placed = SentenceName(observed: project, reserved: context.reserved).placedAlone(.project)
        else { return .init(InspectorKey.sessionStarted.text(start)) }
        return .init(InspectorKey.sessionInProject.text(placed, start))
    }

    /// A clock time, after its day when that is not today.
    private func moment(_ date: Date) -> String? {
        guard let clock = clock(date, seconds: false) else { return nil }
        guard !context.formatter.calendar.isDate(date, inSameDayAs: now) else { return clock }
        return WhenPhrase.dayAtTime.text(context.formatter.day(date, now: now, context: .middleOfSentence), clock)
    }

    /// The path of the process's program, whole (B10's Process).
    private var path: InspectorField.Line {
        guard case let .known(path) = maker?.path, let placed = SentenceName(whole: path).placedAlone(.tool) else {
            return .notKnown()
        }
        return .init(placed)
    }

    /// Who signed the program. A name in the signature is stated only when its certificates lead to Apple
    /// (`SignatureValidity.anchoredToApple`), since any other can name any team; otherwise it is a claim.
    private var signer: InspectorField.Line {
        guard case let .known(signing) = maker?.signing else { return .notKnown() }
        let identifier = SentenceName(whole: signing.signingIdentifier).placedAlone(.tool)
        switch signing.validity {
        case .anchoredToApple where signing.isPlatformBinary:
            return .init(SignerKey.partOfMacOS.text(), note: identifier)
        case .anchoredToApple:
            if let team = signing.teamIdentifier.flatMap({ placed($0, .tool) }) {
                return .init(SignerKey.team.text(team), note: identifier)
            }
            return identifier.map { .init($0) } ?? .notKnown()
        case .invalid:
            return .init(SignerKey.notValid.text())
        case .notChecked, .validWithoutAppleAnchor:
            guard !signing.isAdHoc else {
                return .init(SignerKey.noOne.text(), note: SignerKey.adHocWhy.text())
            }
            let word = signing.validity == .notChecked ? SignerKey.notChecked : .notConfirmed
            return .init(word.text(), note: claim(of: signing), isKnown: false)
        }
    }

    /// What a signature that was not shown to lead to Apple names, as a claim.
    private func claim(of signing: SigningIdentity) -> String? {
        if let team = signing.teamIdentifier.flatMap({ placed($0, .claim) }) {
            return SignerKey.claimsTeam.text(team)
        }
        return placed(signing.signingIdentifier, .claim).map { SignerKey.claimsIdentifier.text($0) }
    }

    /// Observed text beside words of the package's own: cut and quoted as any name is.
    private func placed(_ text: ObservedString, _ slot: NameSpan.Slot) -> String? {
        SentenceName(observed: text, reserved: context.reserved).placed(slot, bracketed: false)
    }

    /// The processes above, nearest first, a line each, then how many are not listed, with a note where the chain may
    /// go on above the last.
    private var parentChain: [InspectorField.Line] {
        guard case let .known(chain) = inspection.processes else { return [.notKnown()] }
        guard !chain.parents.isEmpty else {
            guard chain.end == .launchd else { return [.notKnown()] }
            return [.init((chain.process.key.pid == 1 ? InspectorKey.noParent : .startedByLaunchd).text())]
        }
        var lines = chain.parents.map(line(of:))
        if chain.leftOut > 0 {
            let key = chain.end == .cutShort ? InspectorKey.atLeastMoreParents : .moreParents
            lines.append(.init(key.text(context.formatter.count(chain.leftOut))))
        }
        if chain.end == .notKnown, let last = lines.popLast() {
            lines.append(last.with(note: InspectorKey.startOfChainNotKnown.text()))
        }
        return lines
    }

    private func line(of parent: InspectedProcess) -> InspectorField.Line {
        guard let name = name(of: parent, atStart: false) else {
            return .init(InspectorKey.parentNotNamed.text(processID(parent)))
        }
        return .init(InspectorKey.parent.text(name, processID(parent)))
    }
}
