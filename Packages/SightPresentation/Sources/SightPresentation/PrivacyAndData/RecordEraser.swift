// SPDX-License-Identifier: Apache-2.0

import Observation
import SightExplain

/// The one way from Settings to deleting everything Sight recorded (docs/engineering/views.md §20.3).
///
/// Only the app has one that reaches the record. Tests play it, and demo mode is given none, so neither can delete
/// anything. It is observable: the page shows `standing` and keeps no copy, so what is shown is never older.
@MainActor
public protocol RecordEraser: AnyObject, Observable {
    /// How the record stands. It is kept true for as long as copies of something deleted may be in the files, so that
    /// the page's line goes when they do.
    var standing: RecordStanding { get }

    /// Looks again how the record stands. It is never called while `erase()` is under way. A look that began before
    /// can still be, and then it must not put its answer in the place of the one `erase()` gives.
    func refresh() async

    /// Deletes everything Sight recorded for this account, or gives why nothing was: then all of it is there still.
    /// `standing` says how it stands after the act before this returns.
    func erase() async -> EraseFailure?
}
