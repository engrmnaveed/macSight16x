// SPDX-License-Identifier: Apache-2.0

// The names of a clean spike's report for Scripts/check-notify-only: the block the writer's path depends on, as
// pinned. This file is never built: no target or package includes Scripts/fixtures.

/// The report's file and its temporary sibling, in the report's folder.
enum ReportFile {
    static let name = "s6-report.json"
    static let temporaryName = "s6-report.json.partial"
}
