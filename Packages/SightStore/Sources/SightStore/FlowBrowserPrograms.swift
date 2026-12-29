// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightActorsCore
import SightCore
import SightFlows

/// Finds the stored processes that ran a browser's program, whoever their connections are stored for: a browser's
/// helper that connects for macOS, or a renamed copy (store.md §15.8).
///
/// Each stored program is asked about by the pipeline's own rule. One thing is added to it. A process whose signature
/// was not read counts as a browser's where another at the same path was: a copy that was read once is then known on
/// every other day too.
///
/// A clearing cannot be undone, and one that finds nothing says that all is well. So a damaged row must hide no
/// browser, and must not count against any program but its own (`StoredProgram`).
enum FlowBrowserPrograms {
    /// The processes, by row, that have a connection outside any session with its far end, where the list says that
    /// their program's far ends are not kept.
    static func processes(of browsers: BrowserList, in connection: Database) throws -> [Int64] {
        let programs = try FlowRow.fetchAll(connection.cachedStatement(sql: StoreSQL.programs), [:])
            .map(StoredProgram.init).filter { !$0.isKept(by: browsers) }
        guard !programs.isEmpty else { return [] }
        // By their bytes: text that only looks the same is another path.
        let browsersPaths = Set(programs.filter { $0.isBrowsers(by: browsers) }.map { Array($0.path.utf8) })
        let found = try connection.cachedStatement(sql: StoreSQL.programProcesses)
        return try FlowRow.read(found, ["paths": FlowColumns.list(programs.map(\.path))]) { row in
            let process = try StoredProgram(row)
            // At a browser's path only a signature that says otherwise tells a process from it.
            let isTakenForOne = !process.isVouchedFor && browsersPaths.contains(Array(process.path.utf8))
            guard isTakenForOne || !process.isKept(by: browsers) else { return nil }
            return try row.value("id")
        }
    }
}

/// The program on a process's row as a clearing asks a list of browsers about it.
///
/// What this version cannot read of a signature is read as whatever would let a list find a browser by it. So of a
/// listed browser's signature no mark, no flag and no check can hide whose it is. Such a signature vouches for nobody:
/// the program is asked about without it as well.
private struct StoredProgram {
    /// Where the program is. Untrusted.
    let path: String
    /// Whether the path may have been cut. A mark that is neither 0 nor 1 says so.
    private let isPathCut: Bool
    private let signing: SigningIdentity?
    /// Whether the signature is there and every part of it could be read.
    let isVouchedFor: Bool

    init(_ row: FlowRow) throws {
        path = try row.value("path")
        let mark: Int64 = try row.value("path_truncated")
        isPathCut = mark != 0
        do {
            signing = try row.signingIdentity()
            isVouchedFor = signing != nil
        } catch is FlowValueRefusal {
            (signing, isVouchedFor) = try (row.damagedSigning(), false)
        } catch FlowRowRefusal.malformed {
            (signing, isVouchedFor) = try (row.damagedSigning(), false)
        }
    }

    /// Whether the rule lets the program's far ends be kept.
    func isKept(by browsers: BrowserList) -> Bool {
        !isBrowsers(by: browsers) && (isVouchedFor || keeps(signing: nil, by: browsers))
    }

    /// Whether the program is a browser's, or may be one's, by what its row says. A program at the same path whose
    /// signature was not read then counts as one too. The doubt that a damaged signature leaves is no such word: it
    /// costs this program alone.
    func isBrowsers(by browsers: BrowserList) -> Bool {
        !keeps(signing: signing, by: browsers)
    }

    private func keeps(signing: SigningIdentity?, by browsers: BrowserList) -> Bool {
        browsers.keepsFarEnds(
            ofProgramAt: ObservedString.stored(path, truncated: isPathCut).map { .known($0) } ?? .unknown(.notReported),
            signing: signing.map { .known($0) } ?? .unknown(.notReported)
        )
    }
}

private extension FlowRow {
    /// A process's signature of which a mark, a flag or the check cannot be read: each of those as it rules no listed
    /// browser out, and all else as it is stored.
    func damagedSigning() throws -> SigningIdentity? {
        guard let identifier: String = try optional("signing_id") else { return nil }
        let team: String? = try optional("team_id")
        return try SigningIdentity(
            signingIdentifier: text(identifier, isCut: "signing_id_truncated"),
            teamIdentifier: team.map { try text($0, isCut: "team_id_truncated") },
            isPlatformBinary: value("platform") != Int64(0),
            isAdHoc: value("ad_hoc") == Int64(1),
            validity: codedIfKnown("validity") ?? .notChecked
        )
    }

    private func text(_ text: String, isCut mark: String) throws -> ObservedString {
        try ObservedString.stored(text, truncated: value(mark) == Int64(1)) ?? ObservedString(text)
    }
}

extension FlowColumns {
    /// A list to bind as one value, which the statement takes apart with `json_each`.
    static func list(_ values: some Encodable) throws -> String {
        guard let text = try String(bytes: JSONEncoder().encode(values), encoding: .utf8) else {
            throw FlowRowRefusal.malformed
        }
        return text
    }
}
