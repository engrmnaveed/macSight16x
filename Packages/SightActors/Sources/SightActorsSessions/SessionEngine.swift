// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore

/// Keeps every agent session's life, members, project and host, from one process stream and the lineage resolver's
/// answers (actors-and-agents §4, "The engine").
///
/// A pure value: it reads nothing but the events and the values it is given, no clock and no disk, and logs nothing.
/// It owns the process table, the attribution memory and the resolver. Each event goes into the table at once; the
/// processes it concerns are resolved when its moment ends (an event at another moment, a gap, a marker, or
/// `settle()`), oldest start first, so that every process is resolved after its ancestors, and one that replaced its
/// program before its descendants. The rules it applies are the session rules of this package; what it adds is when
/// to ask them and what to pass. Its owner calls `settle()` only when no event of the latest moment can still come.
public struct SessionEngine<Recognizer: SessionAgentRecognizer>: Sendable {
    /// The process table, as of the latest event.
    public internal(set) var table: ProcessTableState

    /// The attribution memory, as of the latest moment resolved.
    public internal(set) var memory: AttributionMemory

    /// Every session kept: each one going on, each ended one with a member still running, and the newest ended others.
    public internal(set) var sessions: [SessionRoot: AgentSession] = [:]

    /// How many ended sessions were dropped to stay within the limit. The store keeps the history.
    public internal(set) var endedSessionsDropped = 0

    /// How many events were applied at or before the moment `settle()` last settled through. Each is an event that came
    /// after the moment it belongs to was closed, which `settle()`'s contract rules out; the event is applied all the
    /// same. An owner whose stream keeps the contract holds this at zero.
    public internal(set) var eventsAfterSettle = 0

    /// What the stream has said of the first pass over the signatures (`ProcessEvent.firstPassEnded`).
    var firstPass = FirstPass.notTold

    var resolver: LineageResolver<Recognizer>
    let home: ProjectRule
    let startsAreExact: Bool
    let limits: SessionEngineLimits
    var projectIDs: any ProjectIDSource
    var ledger = ProjectLedger()
    /// How many kept sessions have each project with an identifier, so that the ledger forgets a folder with its last.
    var projectHolders: [ProjectFolder: Int] = [:]

    /// The latest answer for each process the table holds that was resolved, and its place in a session.
    var tracked: [ProcessKey: Tracked] = [:]
    /// The running members of each kept session, its root left out.
    var membership: [SessionRoot: Membership] = [:]
    /// The kept sessions each process is root of.
    var rootedAt: [ProcessKey: [SessionRoot]] = [:]
    /// The kept sessions that each process still running hosts (`SessionEngine+Hosts`).
    var hostedBy: [ProcessKey: [SessionRoot]] = [:]
    /// The program each session dropped was recognized by, under its root process, as long as the table holds that
    /// process's record: a process reported late can still name the session.
    var droppedPrograms: [ProcessKey: [(session: SessionRoot, program: SessionRootProgram)]] = [:]
    /// For each session a process stopped holding open at the moment being resolved, its root or a member that runs its
    /// agent, the latest time one did. Empty between moments: a process that left while another held the session open
    /// never gives the session's end.
    var holderExits: [SessionRoot: AgentSession.End] = [:]
    /// Ended sessions in the order they ended, for dropping the oldest.
    var endedOrder: [SessionRoot] = []
    /// Whether a review found an ended session with no member running since the engine last looked for one to drop.
    var mayDropEnded = false

    /// The processes with news at the moment not yet resolved, and what the news was.
    var news: [ProcessKey: News] = [:]
    /// The final record of each process whose exit is news: over its limit, the table may let go of one before the
    /// moment is resolved. Apart from the news, whose storage is kept from one moment to the next.
    var finalRecords: [ProcessKey: ObservedProcess] = [:]
    /// The processes the table let go of since the last moment was resolved.
    var released: [ProcessKey] = []
    /// The moment of the latest event outside a run.
    var moment: Date?
    /// The latest moment `settle()` settled through, the moment under way when it was called.
    var settledThrough: Date?
    /// A run under way: the opening, until its marker, or a resync.
    var run: Run? = .opening
    /// The latest gap in observation the stream reported.
    var latestGap: ObservationGap?
    /// Whether a gap that a resync makes good has come and no resync since has reached its marker: what the engine
    /// holds is then as of before that gap, also once the stream has ended and another is subscribed to.
    var isBehind = false
    /// The events of a second opening, held until it is read: at most `ProviderStream.openRecordLimit` and one.
    var heldOpening: [ProcessEvent] = []
    /// Whether a second opening's marker has come and the engine waits for the new stream's first moment after it.
    var reopeningWaits = false
    /// The processes a resync under way reported or ended, so that those it left out are known at its marker.
    var restatedByRun: Set<ProcessKey> = []
    /// Whether the news held is only what a change of registry file restated after the moment under way was settled: it
    /// waits for the next moment, to be resolved with that moment's news.
    var restatesAwaitNextMoment = false
    /// Whether a change of registry file has still to be worked out for what runs, with the moment under way, the next
    /// one or the run: until then a process that only the new file knows as an agent has no session.
    var changeOfFileWaits = false
    /// Whether the doubt of some answer kept over a change of registry file waits to be asked about when the moment
    /// under way is resolved.
    var keptAnswersWait = false
    /// How many moments were resolved.
    var moments = 0
    /// What the answers rest on that may still be read, for each process that is still to be read itself or whose
    /// answer rests on another.
    var notes: [ProcessKey: Notes] = [:]
    /// For each process whose reading may change the answers of others, those that rest on it (`Notes.restsOn`).
    var restingOn: [ProcessKey: Set<ProcessKey>] = [:]
    /// What a program read in the moment being resolved corrects. Empty between moments.
    var corrections = Corrections()
    /// The processes whose answers were worked out again with no news of them, since the engine's owner last asked
    /// (`takeAnsweredAgain()`). It holds no process the table let go of.
    var answeredAgain: Set<ProcessKey> = []

    /// Makes an engine for a stream from its first event, the start of its opening.
    ///
    /// - `began` is when its owner began resolving processes as they appear, on the wall clock that process start
    ///   times come from: sessions whose root started no later read as possibly incomplete.
    /// - `home` is the rule made with the account's real home folder.
    /// - `startsAreExact` says whether the provider reports every start and exit as it happens.
    /// - The memory holds `memoryCapacity` processes, by default twice every process a stream can still ask about: the
    ///   most it holds running and the most exited records the table keeps, before a moment and after it.
    public init(
        recognizer: Recognizer,
        began: Date,
        home: ProjectRule,
        startsAreExact: Bool,
        projectIDs: some ProjectIDSource = RandomProjectIDs(),
        limits: SessionEngineLimits = SessionEngineLimits()
    ) {
        resolver = LineageResolver(recognizer: recognizer)
        table = ProcessTableState(exitedLimit: limits.exitedLimit, keptAfterExit: limits.keptAfterExit)
        // Room is set aside as the memory fills: nothing here must not allocate, and a stream rarely holds near the
        // most processes it can.
        memory = AttributionMemory(
            capacity: limits.memoryCapacity ?? 2 * (ProviderStream.openRecordLimit + table.exitedLimit),
            began: began,
            reserving: .asNeeded
        )
        self.home = home
        self.startsAreExact = startsAreExact
        self.projectIDs = projectIDs
        self.limits = limits
    }

    /// An engine that begins again at `began`, for a new stream, and holds nothing this one learned of any process: the
    /// one a new start would make with the same settings. It goes on with the same source of project identifiers, so
    /// that none it gave ever names another project.
    func startedOver(recognizer: Recognizer, began: Date) -> SessionEngine {
        SessionEngine(
            recognizer: recognizer,
            began: began,
            home: home,
            startsAreExact: startsAreExact,
            projectIDs: projectIDs,
            limits: limits
        )
    }

    /// The most ended sessions with no member still running that it keeps.
    var endedSessionLimit: Int {
        max(0, limits.endedSessionLimit)
    }

    /// The recognizer in use.
    public var recognizer: Recognizer {
        resolver.recognizer
    }

    /// Whether a run is under way, the opening or a resync: nothing is resolved until its marker.
    public var isInRun: Bool {
        run != nil
    }

    /// Whether the stream has said that the first pass over the signatures is over, and the moment it said so at is
    /// settled: every agent known by then has its session. A second opening takes it back, until the new stream says
    /// it; a resync of the provider does not. A change of registry file (`replaceRecognizer(_:)`) takes it back until
    /// what it restates is resolved.
    public var isFirstPassOver: Bool {
        firstPass == .settled && !changeOfFileWaits
    }

    /// The latest answer for a process, or `nil` if the engine has not resolved it or no longer holds it.
    public func answer(for process: ProcessKey) -> ProcessAnswer? {
        tracked[process].map { held in
            ProcessAnswer(
                attribution: held.answer,
                mayHaveLostSession: held.mayHaveLostSession,
                rootProgram: held.rootProgram,
                awaitsSignature: awaitsSignature(process, held)
            )
        }
    }

    /// Whether a session going on is idle at the stream's latest moment, or `nil` when that is not asked: the session
    /// is not kept or has ended, or a run is under way. The quiet is never counted from before the end of the latest
    /// gap the session may have been going on during.
    public func idleness(of root: SessionRoot) -> SessionIdleness? {
        guard run == nil, let session = sessions[root], !session.life.isEnded,
              let now = table.latest else { return nil }
        return IdleRule.idleness(
            of: session.activity,
            firstSeen: session.firstSeen,
            latestGapEnd: session.gaps.latest?.to,
            now: now
        )
    }
}

/// The limits a session engine keeps to.
public struct SessionEngineLimits: Sendable, Hashable {
    /// The most exited records its table keeps.
    public var exitedLimit = ProcessTableState.defaultExitedLimit

    /// How long its table keeps an exited record that nothing names as a parent.
    public var keptAfterExit = ProcessTableState.defaultKeptAfterExit

    /// How many processes its memory holds, or `nil` for as many as it can need: twice the most a stream holds running
    /// (`ProviderStream.openRecordLimit`) and the table keeps exited (`exitedLimit`) together.
    ///
    /// Twice, because the engine remembers what is new at a moment before it forgets what is gone, and each can be all
    /// that the table holds: for a moment, both are in the memory. So with `nil` it lets go of no process on a stream
    /// that keeps its contract, and no program can push another out of it. It is worked out from the two limits, so a
    /// change to either moves it.
    ///
    /// **A smaller number decides how much Sight can store.** From the first process the memory lets go of, every
    /// answer of no session that is worked out says that it may have lost one (`ProcessAnswer.mayHaveLostSession`), for
    /// as long as the engine runs. The other thing that sets it is a change of registry file or of the person's
    /// answers, for the answers it puts in doubt (docs/engineering/actors-and-agents.md §2). The flow pipeline keeps no
    /// far end of a connection whose process has such an answer (docs/engineering/store.md §15.9). So before setting
    /// this, count those answers. `SessionCounts.memoryEvictions` says how many processes were let go of.
    public var memoryCapacity: Int?

    /// How many ended sessions with no member still running it keeps; older ones are dropped. The store keeps history.
    public var endedSessionLimit = 256

    /// The defaults.
    public init() {}
}

extension SessionEngine {
    /// A run of the stream that restates what is known, resolved whole at its marker.
    enum Run: Sendable, Hashable {
        case opening
        case resync
        /// The opening of a new stream, after a gap of this reason: held whole until its marker, then read as a resync.
        case reopening(GapReason)
    }

    /// How far the end of the first pass over the signatures is known.
    enum FirstPass: Sendable, Hashable {
        /// The stream has not said that it is over.
        case notTold
        /// The stream has said so, at the moment under way: what that moment tells is not worked out yet.
        case told
        /// The moment it was told at is settled.
        case settled
    }

    /// What happened to a process at the moment not yet resolved.
    struct News: Sendable {
        /// The stream reported it for the first time.
        var appeared = false
        /// Its first sighting was then too. A process held back over the open record limit appeared later.
        var started = false
        /// It was seen to run another program than before, not only more of the one it ran, as a signature read late.
        var leftItsProgram = false
        /// It exited.
        var exited = false
        /// Reported live, outside a run: a start, a change or an exit seen as it came.
        var isLive = true
        /// Only noted to be resolved again, with no event of the moment about it yet: an event that comes after it is
        /// news of its own, as if the note had not been made.
        var isRestated = false
        /// Noted for no other reason than that a program above it was read late (`workOutAgain`).
        var isCorrection = false
        /// The moment of the latest event about it.
        var moment: Date
        /// For news a resync gave, or a program that only the final record gives, the process's last sighting before
        /// it: what changed came at some time after.
        var sightedBefore: Date?
        /// Running before a resync that left it out: it exited at some time inside the gap before the resync.
        var leftOutOfRun = false
        /// It runs another program than when it was last resolved, whether that was seen live, only in a resync or only
        /// in its final record.
        var ranAnother = false

        /// Whether it is activity of the process kind: a start, another program in its place or an exit, seen live. A
        /// fact that was only read is none: the process did nothing then.
        var isActivity: Bool {
            isLive && (started || leftItsProgram || exited)
        }
    }

    /// A resolved process: its latest answer and where it counts in a session.
    struct Tracked: Sendable {
        var answer: Attribution
        /// The kept session it is a member of, never one it is root of.
        var member: SessionRoot?
        var runsTheAgent: Bool
        var mayHaveLostSession: Bool
        /// The program the session the answer names was recognized by, or `nil` if it names none. Held here too, since
        /// the engine may no longer keep that session when it is asked.
        var rootProgram: SessionRootProgram?
        /// Whether an answer of no session is in doubt only until the engine has asked whether the change of registry
        /// file that brought the doubt can have shown a session missed (`askKeptAnswers()`).
        var doubtWaits = false
        /// Whether its own walk by parents found the session. The memory then keeps it for the process, but for a walk
        /// cut short that met nothing the memory knew. Not when the answer names none, or rests on the process the
        /// system holds responsible.
        var isRemembered = true
        /// Whether it is noted that the memory keeps a session for it: that one, or since then one that another's walk
        /// found on its way past.
        var isKept = true
    }

    /// The running members of a session, its root left out.
    struct Membership: Sendable {
        var running: Set<ProcessKey> = []
        var runningTheAgent: Set<ProcessKey> = []
    }
}
