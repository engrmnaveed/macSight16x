// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
@testable import SightExplain
import Testing

/// The processes above the one that made a connection: a walk that keeps to the attribution's rules, always ends, and
/// names no other account's program.
struct ProcessChainTests {
    typealias Table = Processes.Table

    /// A line of processes, each started by the next, up to the last, whose parent is `top`.
    static func line(_ count: Int, top: Observed<ProcessKey>) -> [ObservedProcess] {
        let keys = (0 ..< count).map { Processes.key(Int32(100 + $0), at: Int64(10000 - $0)) }
        return keys.enumerated().map { index, key in
            let parent = index + 1 < count ? .known(keys[index + 1]) : top
            return Processes.record(key, parent: parent, name: "p\(index)")
        }
    }

    static func names(_ chain: ProcessChain) -> [String?] {
        chain.parents.map { parent in
            guard case let .known(name) = parent.name else { return nil }
            return name.untrusted
        }
    }

    @Test func `the parents are listed nearest first, up to launchd, which is not listed`() throws {
        let chain = try Processes.chain()
        #expect(chain.process.key == Processes.curl)
        #expect(chain.process.path == .known(ObservedString("/usr/bin/curl")))
        #expect(chain.parents.map(\.key) == [Processes.claudeCode, Processes.terminal])
        #expect(Self.names(chain) == ["Claude Code", "Terminal"])
        #expect(chain.leftOut == 0)
        #expect(chain.end == .launchd)
    }

    @Test func `a process the table does not hold has no chain, even if its pid was reused`() {
        let table = Table(Processes.sample())
        #expect(ProcessChain(of: Processes.key(999, at: 1), in: table) == nil)
        #expect(ProcessChain(of: Processes.key(Processes.curl.pid, at: 301), in: table) == nil)
    }

    @Test func `a parent not known, or not in the table, ends the chain and says so`() throws {
        let unknown = try Processes.chain(in: Processes.sample(terminalParent: .unknown(.notReported)))
        #expect(unknown.parents.count == 2)
        #expect(unknown.end == .notKnown)
        let gone = try Processes.chain(in: Processes.sample(terminalParent: .known(Processes.key(77, at: 1))))
        #expect(gone.parents.count == 2)
        #expect(gone.end == .notKnown)
    }

    /// Only `launchd` itself has pid 0 above it.
    @Test func `launchd has nothing above it, and nothing else is started by pid 0`() throws {
        let zero = Processes.key(0, at: 0)
        let launchd = try Processes.chain(
            of: Processes.launchd,
            in: [Processes.record(Processes.launchd, parent: .known(zero), name: "launchd", account: .known(0))]
        )
        #expect(launchd.parents.isEmpty)
        #expect(launchd.end == .launchd)
        let other = try Processes.chain(in: [Processes.record(Processes.curl, parent: .known(zero))])
        #expect(other.end == .notKnown)
    }

    /// A pid used again: the parent the record names started after its child.
    @Test func `a parent that did not start before its child is not followed`() throws {
        let later = Processes.key(500, at: 400)
        let chain = try Processes.chain(in: [
            Processes.record(Processes.curl, parent: .known(later), name: "curl"),
            Processes.record(later, parent: .known(Processes.launchd), name: "later"),
        ])
        #expect(chain.parents.isEmpty)
        #expect(chain.end == .notKnown)
    }

    /// The table here says every process started before every other, so the order of starts stops nothing: a loop, and
    /// a process that is its own parent, end at the first process passed twice.
    @Test func `a loop ends where it closes, whatever the table says of the order`() throws {
        let (first, second, third) = (Processes.key(10, at: 3), Processes.key(11, at: 2), Processes.key(12, at: 1))
        let table = Table([
            Processes.record(first, parent: .known(second), name: "a"),
            Processes.record(second, parent: .known(third), name: "b"),
            Processes.record(third, parent: .known(first), name: "c"),
        ], anyOrder: true)
        let chain = try #require(ProcessChain(of: first, in: table))
        #expect(Self.names(chain) == ["b", "c"])
        #expect(chain.leftOut == 0)
        #expect(chain.end == .notKnown)

        let own = Table([Processes.record(first, parent: .known(first), name: "a")], anyOrder: true)
        let alone = try #require(ProcessChain(of: first, in: own))
        #expect(alone.parents.isEmpty)
        #expect(alone.end == .notKnown)
    }

    @Test(arguments: [(16, 0), (17, 1), (40, 24)])
    func `the nearest sixteen parents are kept and the rest counted`(_ parents: Int, _ leftOut: Int) throws {
        let records = Self.line(parents + 1, top: .known(Processes.launchd))
        let chain = try Processes.chain(of: records[0].key, in: records)
        #expect(chain.parents.count == min(parents, ProcessChain.mostParents))
        #expect(Self.names(chain).first == "p1")
        #expect(chain.leftOut == leftOut)
        #expect(chain.end == .launchd)
    }

    /// A chain longer than any real one: the walk stops at its limit, having read no more records than that, and says
    /// that what it counted is the least there can be.
    @Test func `a chain with no end in sight is cut short`() throws {
        let records = Self.line(5000, top: .known(Processes.launchd))
        let table = Table(records)
        let chain = try #require(ProcessChain(of: records[0].key, in: table))
        #expect(chain.parents.count == ProcessChain.mostParents)
        #expect(chain.leftOut == ProcessChain.mostLinks - ProcessChain.mostParents)
        #expect(chain.end == .cutShort)
        #expect(table.reads == ProcessChain.mostLinks + 1)
    }

    /// `../decisions.md` #62 a: a chain that passes through another account's program shows that there is one, and
    /// nothing of it. Root's `login`, between a terminal and its shell, is named.
    @Test func `another account's process above keeps its number and loses its name, path and signer`() throws {
        let (shell, other, login) = (Processes.key(20, at: 50), Processes.key(21, at: 40), Processes.key(22, at: 30))
        let signing = Observed.known(Signers.anchored)
        let chain = try Processes.chain(in: [
            Processes.record(Processes.curl, parent: .known(shell), name: "curl"),
            Processes.record(
                shell, parent: .known(other), name: "private", path: "/private/path", signing: signing,
                account: .known(502)
            ),
            Processes.record(
                other, parent: .known(login), name: "unsure", path: "/unsure/path", signing: signing,
                account: .unknown(.notReported)
            ),
            Processes.record(login, parent: .known(Processes.launchd), name: "login", account: .known(0)),
        ])
        #expect(chain.parents.map(\.key) == [shell, other, login])
        #expect(Self.names(chain) == [nil, nil, "login"])
        for parent in chain.parents.prefix(2) {
            #expect(!parent.path.isKnown)
            #expect(!parent.signing.isKnown)
        }
        #expect(chain.end == .launchd)
    }

    @Test func `a chain prints as a placeholder`() throws {
        let chain = try Processes.chain()
        #expect("\(chain)" == "<process chain>")
        #expect("\(chain.process)" == "<inspected process>")
        #expect(Mirror(reflecting: chain).children.isEmpty)
        #expect(Mirror(reflecting: chain.process).children.isEmpty)
    }
}

/// Signatures, made up.
enum Signers {
    static func make(
        _ validity: SignatureValidity,
        identifier: String = "com.example.tool",
        team: String? = "EXAMPLETM1",
        platform: Bool = false,
        adHoc: Bool = false
    ) -> SigningIdentity {
        SigningIdentity(
            signingIdentifier: ObservedString(identifier),
            teamIdentifier: team.map { ObservedString($0) },
            isPlatformBinary: platform,
            isAdHoc: adHoc,
            validity: validity
        )
    }

    static let anchored = make(.anchoredToApple)
}
