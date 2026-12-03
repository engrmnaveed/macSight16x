---
paths:
  - "App/**"
  - "Packages/SightUI/**"
  - "Packages/SightExplain/**"
---

# Interface code

Read the artboard's entry in `docs/design/screen-spec.md` and its notes in the Claude Design project before building a screen.

- Native only. SwiftUI first, AppKit where SwiftUI cannot do it (status item, popover, non-activating panel, large tables). Never port HTML or CSS from a design frame.
- Every color, type style, spacing, radius and fixed size comes from the generated tokens in `SightUI`. A literal color or point size in a view is a defect.
- Text people read sits on a solid surface token. Glass is for chrome only. Check screens with Reduce Transparency and Increase Contrast on.
- The accent color means "agent or bot" or "selected". Status colors are never used alone: pair each with its glyph and a label.
- A calm screen uses no status color.
- Depth: 1× shows sentences and service names; host names, addresses, ports and tool names start at 4×; PIDs, protocols and raw values start at 16×. An unrecognized destination shows its host name at 1×.
- Sentences come from `SightExplain` templates that follow `docs/design/copy-guide.md`. Do not write user-facing strings inline in views.
- Numbers go through the `SightCore` formatters and use tabular figures wherever they can change.
- The hold prompt is a non-activating panel with no default button and no Return-key binding.
- Menus must make sense as text alone. macOS hides menu item images by default.
- Lists and tables page from the store. Never load an unbounded result set.
- Accessibility is part of the ticket: VoiceOver labels and values, full keyboard access, Reduce Motion respected.
- Every list view implements the six states in screen-spec section F.
- Build and preview screens in demo mode (`SightDemo`), so they run with no extension or permission.
- Never imitate a macOS permission prompt or system alert. Sight reports; the system grants.
