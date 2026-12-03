# Helper

The privileged helper daemon lives here once it exists, from milestone M4. It is not part of the build yet.

It will run as root, registered with `SMAppService`, and handle the work that needs root: packet capture and sensors that cannot be read as the logged-in user. The plan is in `docs/engineering/architecture.md` §1 and §10.

Code here runs as root. It links only the project's own packages, never third-party code, and it is never installed on a development machine (see `CLAUDE.md`).
