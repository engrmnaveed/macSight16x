---
paths:
  - "**/*.swift"
---

# Swift

- Swift 6 language mode with strict concurrency. Fix data-race diagnostics properly; do not silence them with `@unchecked Sendable` or `nonisolated(unsafe)` without a comment explaining why it is safe.
- No force unwraps, `try!` or `fatalError` outside tests and previews.
- Models are `struct`s that are `Sendable`, `Codable` and `Equatable`. Use typed IDs from `SightCore`, not raw integers or strings.
- Errors are typed enums per package. Do not throw strings.
- Anything read from another process, the network or a file on disk is untrusted: validate length and content at the boundary, and pass it on as a distinct type (for example `ObservedString`) so it cannot be interpolated by accident.
- A fact that may not be known is `Observed`: `.known(value)` or `.unknown(reason)`. `Optional` means "there is none". Never stand in for an unknown with zero, an empty string or a default.
- Log through `SightLog` in `SightCore`. Every value is private unless its type is `PubliclyLoggable` (numbers, `Bool`, `StaticString`). Observed text can never be made public.
- Tests live beside their package and mirror its file names. Prefer table-driven tests and fixtures over mocks.
- Public API in a package has a one-line doc comment that says what it does, not how.
- Keep files focused: one main type per file, extensions for protocol conformances.
