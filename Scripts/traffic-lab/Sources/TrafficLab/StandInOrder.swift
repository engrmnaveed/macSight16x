// SPDX-License-Identifier: Apache-2.0

/// The programs that stand in for others in the lab. Each is a copy of the lab's own program under another name, in the
/// lab's folder.
enum StandInName: String, Sendable, Hashable, CaseIterable {
    /// An agent that the lab's registry knows.
    case agentOne = "lab-agent-one"
    /// Another agent that it knows.
    case agentTwo = "lab-agent-two"
    /// A program that nobody knows: an agent's long-lived child, or a program of its own.
    case worker = "lab-worker"
    /// A browser, by the list of browsers the lab is run with.
    case browser = "lab-browser"

    /// Where its program is in the lab's folder.
    var path: String {
        self == .browser ? Self.browserBundle + "/Contents/MacOS/" + rawValue : rawValue
    }

    /// The browser's bundle in the lab's folder.
    static let browserBundle = "Lab Browser.app"
}

/// Where a connection goes and what it asks for.
struct LabTarget: Sendable, Hashable {
    let port: UInt16
    let request: LabRequest

    /// The address for `curl`.
    var address: String {
        "http://127.0.0.1:\(port)\(request.path)"
    }

    /// The same target for a later number, or `nil` past the highest one.
    func numbered(_ number: Int) -> LabTarget? {
        LabRequest(token: request.token, number: number, hold: request.hold).map { LabTarget(port: port, request: $0) }
    }
}

/// What a stand-in is told to do, one line each on its standard input. The lab writes the lines and a stand-in passes
/// them on, and both are this program, but a line is still read as if anyone had written it.
indirect enum StandInOrder: Sendable, Hashable {
    /// Open a connection itself, some milliseconds from now, and close it when the server has answered.
    case open(LabTarget, after: Int)
    /// Start a shell, some milliseconds from now, that runs `curl` so many times at once, for this number and the ones
    /// after it.
    case shell(LabTarget, count: Int, after: Int)
    /// Start one more shell and keep it, to run what `run` gives it.
    case keepShell
    /// Have a kept shell run one `curl`, some milliseconds from now, or as soon as it is done with the one before. The
    /// kept shells take turns.
    case run(LabTarget, after: Int)
    /// Start another stand-in as a child, and keep it.
    case start(StandInName)
    /// Pass an order on to a child, by its place among those started.
    case tell(Int, StandInOrder)
    /// Exit at once, whatever is still to be done, and leave the children to themselves.
    case quit

    /// The most `curl`s of one shell.
    static let mostAtOnce = 64

    /// The most shells that a stand-in keeps.
    static let mostKept = 8

    /// The longest wait, in milliseconds.
    static let longestWait = 600_000

    /// The most children of one stand-in, and the deepest that an order can be passed on.
    static let mostChildren = 64

    /// The order as a line, without its end.
    var line: String {
        switch self {
        case let .open(target, after): "open \(Self.words(target)) \(after)"
        case let .shell(target, count, after): "shell \(Self.words(target)) \(count) \(after)"
        case .keepShell: "keep-shell"
        case let .run(target, after): "run \(Self.words(target)) \(after)"
        case let .start(name): "start \(name.rawValue)"
        case let .tell(child, order): "tell \(child) \(order.line)"
        case .quit: "quit"
        }
    }

    /// Reads a line, or gives `nil` for one that is no order.
    init?(line: String) {
        self.init(words: line.split(separator: " ", omittingEmptySubsequences: false)[...], depth: 0)
    }

    private init?(words: ArraySlice<Substring>, depth: Int) {
        guard let verb = words.first else { return nil }
        let rest = Array(words.dropFirst())
        switch (verb, rest.count) {
        case ("open", 5), ("run", 5), ("shell", 6):
            guard let order = Self.connecting(rest, keptShell: verb == "run") else { return nil }
            self = order
        case ("keep-shell", 0):
            self = .keepShell
        case ("start", 1):
            guard let name = StandInName(rawValue: String(rest[0])) else { return nil }
            self = .start(name)
        case ("tell", 2...):
            guard depth < Self.mostChildren, let child = Self.number(rest[0], upTo: Self.mostChildren - 1),
                  let order = StandInOrder(words: rest[1...], depth: depth + 1)
            else { return nil }
            self = .tell(child, order)
        case ("quit", 0):
            self = .quit
        default:
            return nil
        }
    }

    /// An order to connect: a target and a wait, and for a shell between them how many at once.
    private static func connecting(_ words: [Substring], keptShell: Bool) -> StandInOrder? {
        guard let target = target(words), let after = number(words[words.count - 1], upTo: longestWait) else {
            return nil
        }
        guard words.count == 6 else {
            return keptShell ? .run(target, after: after) : .open(target, after: after)
        }
        guard let count = number(words[4], upTo: mostAtOnce), count > 0,
              target.numbered(target.request.number + count - 1) != nil
        else { return nil }
        return .shell(target, count: count, after: after)
    }

    private static func words(_ target: LabTarget) -> String {
        "\(target.port) \(target.request.token) \(target.request.number) \(target.request.hold)"
    }

    private static func target(_ words: [Substring]) -> LabTarget? {
        guard let port = UInt16(words[0]), port >= 1024, let token = UInt32(words[1]), let number = Int(words[2]),
              let hold = Int(words[3]), let request = LabRequest(token: token, number: number, hold: hold)
        else { return nil }
        return LabTarget(port: port, request: request)
    }

    private static func number(_ word: Substring, upTo limit: Int) -> Int? {
        Int(word).flatMap { 0 ... limit ~= $0 ? $0 : nil }
    }
}
