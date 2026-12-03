# Extensions

The system extensions live here once they exist. Neither is part of the build yet.

| Folder | What | Arrives |
|---|---|---|
| `NetworkFilter/` | The content-filter system extension (`NEFilterDataProvider`) that attributes each connection and applies its verdict | M2, after spike S1 (M0-03) |
| `EndpointSecurity/` | The Endpoint Security extension for process, file and permission-change events | M5 |

Both need capabilities that Apple grants to a developer account: the Network Extension and System Extension entitlements, and the Endpoint Security entitlement. Until then the project builds and runs without them (`docs/decisions.md` #4). The plan is in `docs/engineering/architecture.md` §1, §5 and §14.

Code here runs as root. It links only the project's own packages, never third-party code, and it is never installed on a development machine (see `CLAUDE.md`).
