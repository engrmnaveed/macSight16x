// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightActorsCore
import SightCore
import SightFlows

/// Finds the stored processes that ran a browser's program, whoever their connections are stored for: a browser's
/// helper that connects for macOS, or a renamed copy (store.md §15.8).
///
/// Each stored program is asked about by the pipeline's own rule. Two things are added to it. A process whose signature
/// was not read counts as a browser's where another at the same path was: a copy that was read once is then known on
/// every other day too. And a process that connected for a browser's app too was started by it, which says whose its
/// program is where the browser's own team signed that, wherever it is.
///
/// A clearing cannot be undone, and one that finds nothing says that all is well. So a damaged row must hide no
/// browser, and must not count against any program but its own (`StoredProgram`).
enum FlowBrowserPrograms {
    /// The processes, by row, that have a connection outside any session with its far end, where the list says that
    /// their program's far ends are not kept.
    static func processes(of browsers: BrowserList, in connection: Database) throws -> [Int64] {
        let programs = try FlowRow.fetchAll(connection.cachedStatement(sql: StoreSQL.programs), [:])
            .map(StoredProgram.init)
        let isKept = Dictionary(grouping: programs) { $0.isKept(by: browsers.keepsFarEnds(of:)) }
        let found = try Set(processes(of: isKept[false] ?? [], browsers, in: connection))
            .union(started(isKept[true] ?? [], browsers, in: connection))
        return found.sorted()
    }

    /// Those of some programs whose far ends the list does not let be kept, whoever started them.
    private static func processes(
        of programs: [StoredProgram],
        _ browsers: BrowserList,
        in connection: Database
    ) throws -> [Int64] {
        guard !programs.isEmpty else { return [] }
        // By their bytes: text that only looks the same is another path.
        let browsersPaths = Set(programs.filter { $0.isBrowsers(by: browsers.keepsFarEnds(of:)) }.map(\.pathBytes))
        let found = try connection.cachedStatement(sql: StoreSQL.programProcesses)
        return try FlowRow.read(found, ["paths": FlowColumns.list(programs.compactMap(\.path))]) { row in
            let process = try StoredProgram(row)
            // At a browser's path only a signature that says otherwise tells a process from it.
            let isTakenForOne = !process.isVouchedFor && browsersPaths.contains(process.pathBytes)
            guard isTakenForOne || !process.isKept(by: browsers.keepsFarEnds(of:)) else { return nil }
            return try row.value("id")
        }
    }

    /// Those of the other programs that a listed app started, and whose far ends the list then does not let be kept: an
    /// updater of the browser's, which its own team signed. One was stored under its own name while nobody had read its
    /// signature, and Sight quit before anybody did. Its row learned the signature by a later connection, and that one
    /// was stored for the browser. So it is by its connections that a process is known to be started by one.
    ///
    /// Only that process is: another at the same path may have been started by anybody.
    private static func started(
        _ programs: [StoredProgram],
        _ browsers: BrowserList,
        in connection: Database
    ) throws -> [Int64] {
        let found = try connection.cachedStatement(sql: StoreSQL.programProcessesOfActor)
        return try FlowBrowserActors.listed(by: browsers, in: connection).filter { !$0.isPrograms }.flatMap { app in
            let keeps = { browsers.keepsFarEnds(of: $0, startedBy: app.key) }
            let paths = programs.filter { !$0.isKept(by: keeps) }.compactMap(\.path)
            guard !paths.isEmpty else { return [Int64]() }
            return try FlowRow.read(found, ["paths": FlowColumns.list(paths), "actor": app.id]) { row in
                try StoredProgram(row).isKept(by: keeps) ? nil : row.value("id")
            }
        }
    }
}

/// The program on a process's row as a clearing asks a list of browsers about it.
///
/// What this version cannot read of a signature is read as whatever would let a list find a browser by it. So of a
/// listed browser's signature no mark, no flag and no check can hide whose it is. Such a signature vouches for nobody:
/// the program is asked about without it as well.
struct StoredProgram {
    /// Where the program is, or `nil` where its row does not say. Untrusted.
    let path: String?
    /// Whether the signature is there, or it is known that nobody signed the program, and every part of that could be
    /// read.
    let isVouchedFor: Bool
    /// The program as a list finds it most easily, and the same as if nobody had read its signature.
    private let found, unread: FlowProgram

    /// The path to compare it by.
    var pathBytes: [UInt8] {
        path.map { Array($0.utf8) } ?? []
    }

    init(_ row: FlowRow) throws {
        path = try row.optional("path")
        guard try row.hasProgramMarks("") else {
            // Keep the bytes to find the process, but let none of its program vouch for it.
            found = FlowProgram(path: .unknown(.notReported), signing: .unknown(.notReported))
            unread = found
            isVouchedFor = false
            return
        }
        // A mark that is neither 0 nor 1 says that the path may have been cut.
        let mark: Int64 = try row.value("path_truncated")
        let signing: SigningIdentity?
        do {
            signing = try row.signingIdentity()
            isVouchedFor = signing != nil
        } catch is FlowValueRefusal {
            (signing, isVouchedFor) = try (row.damagedSigning(), false)
        } catch FlowRowRefusal.malformed {
            (signing, isVouchedFor) = try (row.damagedSigning(), false)
        }
        let text = path.flatMap { ObservedString.stored($0, truncated: mark != 0) }
        let place: FlowFact<ObservedString> = text.map { .known($0) } ?? .unknown(.notReported)
        found = FlowProgram(path: place, signing: signing.map { .known($0) } ?? .unknown(.notReported))
        unread = FlowProgram(path: place, signing: .unknown(.notReported))
    }

    /// Whether the program's far ends may be kept, by a question to a list that says so of one.
    func isKept(by keeps: (FlowProgram) -> Bool) -> Bool {
        keeps(found) && (isVouchedFor || keeps(unread))
    }

    /// Whether the program is a browser's, or may be one's, by what its row says. A program at the same path whose
    /// signature was not read then counts as one too. The doubt that a damaged signature leaves is no such word: it
    /// costs this program alone.
    func isBrowsers(by keeps: (FlowProgram) -> Bool) -> Bool {
        !keeps(found)
    }
}

private extension BrowserList {
    /// Of a program by itself, whoever started it.
    func keepsFarEnds(of program: FlowProgram) -> Bool {
        keepsFarEnds(ofProgramAt: program.path, signing: program.signing)
    }
}

private extension FlowRow {
    /// A process's signature of which a mark, a flag or the check cannot be read: each of those as it rules no listed
    /// browser out, and all else as it is stored. That nobody signed the program is not taken from such a row.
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
