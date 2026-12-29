// SPDX-License-Identifier: Apache-2.0

/// The sample tables that say something of an actor or of one of its sessions, as one value that a scenario is made of
/// and carries (`DemoScenario`), so that all that reads them reads the same ones. They are the copy guide's day unless
/// a test makes a day of its own.
///
/// **One row of `actors` is one actor in one session.** Rows of one name are one actor, with a session for each. So an
/// actor's name, or its identifier, says which actor it is and never which session: another table names a session by
/// the part its first process plays, as the session engine knows a session by its root.
struct SampleTables: Equatable {
    var actors = SampleDay.actorRows
    var processes = SampleDay.processRows
    var traffic = SampleDay.traffic
    var scopes = SampleDay.scopeRows
    var reads = SampleDay.reads
    var listeners = SampleDay.listeners
    var earlierStops = SampleDay.earlierStops
}
