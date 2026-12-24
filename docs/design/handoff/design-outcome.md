# 16x Sight — design outcome

Design phase closed 3 December 2026. This is the record that step P15 of `../claude-design-guide.md` needs: where the design is, which directions were chosen, what changed against the tokens, the state of every artboard group, and every place the design departs from `../screen-spec.md` and `../copy-guide.md`.

It was written by the design lead agent at the end of the Claude Design session. **No existing file in `docs/design/` was edited.** Section 9 lists the edits P15 should make to `tokens.json`, `screen-spec.md` and `copy-guide.md`.

## 1. Where the design lives

- **Canvas (the living source):** https://claude.ai/code/artifact/7a26a9ec-9985-4599-8397-7075c1a05943 — private to the owner. Eight pages: Start here, A · Menu bar and Glance, B · Main window, C · Moments, D · Onboarding, E · Settings, F · States, X · Extremes. 69 artboards, each named `ID — Title`, and 29 notes with the decisions per artboard or row.
- **This folder (reference copy):** the owner's export of the whole canvas. `README.md` is the export's own index of all 69 artboards by page. `canvas.json` holds the frames (`artboards`) and every decision note (`annotations`). `sight.css` carries each token as a CSS variable, plus the shared component styles. There is one `.dc.html` per artboard. `_runtime/` only runs the pages in a browser and is not part of the design.
- **Checked on 3 Dec:** the 69 artboards and `sight.css` here are identical to the canvas sources, apart from the three `_runtime` script lines the export adds to each file. Titles and all 29 notes match.
- **Viewing:** start a local web server in this folder (`python3 -m http.server`) and open an artboard's `.dc.html` through it, as `README.md` says. For stills, export PNG or PDF from the canvas.
- **Reference only.** The canvas is web markup and the product is native SwiftUI and AppKit. Nothing from this folder goes into `App/` or `Packages/`.

Start with these three: `Main` (00 — Foundations), `S1-Depth-study`, and `P13-Core-flow-prototype` (press Play on the canvas: menu bar → Glance → hold → Keep stopped → session at 1×, 4×, 16× → inspector).

## 2. What has and has not been checked

| Check | State |
|---|---|
| Owner review | Wave 1 (13 artboards: 00, S1, P13, A0, A1, A3, A4, B2, B7, B10, C1 × 3) was seen and approved on 3 Dec, together with the decisions in section 3. Wave 2 (the other 56) was built to those decisions and has **not** been reviewed frame by frame. |
| Rendering | The lead did not render or screenshot any artboard. Layout heights and wrap points in wave 2 are estimates. |
| Static checks, all 69 | Balanced markup, only known classes, valid template holes, no hex or rgba colour in any artboard, no emoji, no banned wording (threat, attack, breach, alert, warning, suspicious, secure, guarantee, authorize), correct product name. |
| On device | Nothing. See section 7. |

Treat wave 2 as "built, awaiting a visual pass". Each UI ticket should look at its frames on the canvas before rebuilding them natively.

## 3. Directions chosen (owner-approved)

| Decision | Chosen | Where |
|---|---|---|
| P1, menu bar item | **Direction c.** Sixteen cells; when something needs the person, the bottom-right four cells fuse into one 7 px signal: ring (review waiting), pause (held), octagon (stopped). | A0, A1 |
| P6, hold prompt | **Sentence first** (`C1b`). One title-size sentence, then each choice states its consequence. `C1a` and `C1c` stay on the canvas as the record. | C1 |
| Accent | Never a button colour. Accent means agent, bot or the current selection. The prominent button is ink-filled (`ink` background, `surface-1` text). Text links in content are ink with an underline. | everywhere |
| Depth dial | Glyphs are one cell (1×), four cells (4×), sixteen cells (16×). The 16× glyph is the mark. | 00, S1 |
| Glass | Nothing a person reads sits on glass. The popover is a 6 px glass rim around solid content; the sidebar is glass; the hold prompt and sheets are solid. | A3, X1, X2 |
| Calm | In-scope and healthy states are neutral (grey check and word). Colour appears only on New, Held, Stopped and exposure, always with glyph and word. Whole-Mac chart lines are neutral; an agent's own line may be accent. | everywhere |
| Signals on a hold | Strongest first: credentials read, upload size, new destination. | C1, A4, B2, B10 |
| Paused | Neutral, not `warn`: pausing is the person's own choice. | A6, C4 |
| No pictograms for camera, screen recording or microphone | Permissions are named in words; the row's icon is the app. | B12, B18 |

## 4. Tokens

**No token value was changed.** Every colour, type style, radius and spacing step in the artboards is `tokens.json` v1.

Proposed additions (decide in P15):

| Proposal | Value | Why |
|---|---|---|
| `size-row-2` | `44px` | Two-line actor rows in Glance (A3, A4, A6). `size-row` (36 px) stays for one-line rows. Note that B6 draws its two-line rows at 56 px; pick one value. |
| Increase Contrast mapping | `line` → `line-strong`, `line-strong` → `ink`, `ink-3` → `ink-2`, `ink-2` → `ink`, glass → `surface-0` opaque; outlines on quiet buttons, chips, agent tiles, cards and floating panels; unlit meter cells at 40% | X1 to X3. Uses existing values only. |
| Increase Contrast status colours | not defined | `notice`, `warn` and `danger` sit near 6:1 on `surface-1` light, under the 7:1 that setting usually targets. Mitigated on X3 by weight 600 plus glyph. |

Added after the design phase (M1-11, lead's ruling of 9 Dec 2026). They record what the frames and the `increaseContrast` rules already state; none is new design:

| Token | Value | From |
|---|---|---|
| `control` (type style) | 13px / 18px, weight 500 | The `.btn` label in `sight.css`; no type style had it |
| `stroke-sparkline` | 1.25px | `.spk` in `sight.css` |
| `stroke-sparkline-contrast` | 1.75px | The `increaseContrast` rule for sparklines |
| `stroke-dash-on`, `stroke-dash-off` | 3px, 2px | The dashed sent line on A3 |
| `cell-off` with Increase Contrast | ink at 40% (`#141A1A66`, `#EEF2F166`) | The `increaseContrast` rule for unlit meter cells |

Derived values that are not tokens and should stay derived: radius 6 px inside a segmented control (8 − 2) and radius 10 px inside the popover (16 − 6), both from the concentric-corner rule.

Stand-ins that are not tokens and must not be built: `--glass`, `--glass-tinted`, wallpapers, window controls, monogram app tiles, CSS-drawn glyphs. The build uses system materials, real app icons and SF Symbols.

One correction made during the audit: the 20 px app tile drew its monogram at about 7 px. It is now 10 px, the design system's minimum. Real icons replace it anyway.

## 5. State of each artboard group

| Group | Artboards | Themes | State |
|---|---|---|---|
| Start | 00 Foundations, S1 Depth study, P13 prototype | L/D, L, D with a theme tweak | Approved |
| A, menu bar | A0, A1 | L/D + tinted bar | Approved |
| A, menu bar | A2 | L/D | Built |
| A, Glance | A3, A4 | L/D | Approved |
| A, Glance | A5, A6 (paused), A6 (protection off) | L/D | Built |
| A, dropdowns | A7a (L/D), A7b to A7f (D) | as spec | Built |
| B, main window | B2, B7 (L/D), B10 (D) | as spec | Approved |
| B, main window | B1, B3, B6, B9, B12, B14, B16, B18 (L/D); B4, B8, B13, B15 (L); B5, B11, B17 (D) | as spec | Built |
| C, moments | C1 (three layouts, L/D) | L/D | Approved, sentence first chosen |
| C, moments | C2 (L/D), C3 (L), C4 (D), C5 (L), C6 (L/D) | as spec | Built |
| D, onboarding | D1 to D8 | L | Built |
| E, settings | E1 to E6 | L | Built |
| F, states | F1 Glance (D), F2 to F7 (L): six states each | one theme | Built |
| X, extremes | X1, X2 (six variants each), X3 (L/D), X4 (D), X5 (L) | as P12 | Built |

Light and dark pairs sit side by side inside one artboard, not as two frames.

## 6. Departures from the documents

### From `screen-spec.md`

| ID | Spec | Design | Why |
|---|---|---|---|
| A1 | One agents-row cell changes shape | Four cells fuse into one 7 px glyph | A 3 px cell cannot show a ring, a pause and an octagon apart, and on a light bar `warn` is close to black. Cost: while a signal shows, the network and agents rows show two cells each. |
| A1 | Protection off: slash through the agents row | One slash across the whole mark | A diagonal through a 15 × 3 px row does not read. |
| A1 | Recording dot | Template colour | Colour stays reserved for the signal. |
| A3 | Row sentence "Working in acme-api · talking to Anthropic" | Project beside the name, sentence below ("Talking to Anthropic") | The one-line form truncates at 360 px. |
| A3, A4 | Rows at `size-row` | Two-line rows are 44 px | See section 4. |
| A4 | Up to four actor rows | Four, which puts the popover at its 640 px limit | One more row and the middle scrolls. |
| B2 | Sections stacked | Working now and the feed sit in two columns | Nothing clips at 760 px with the hold card present. B1 keeps the same layout. |
| B6 | Time active as its own field | Folded into the state line; rows are 56 px | Fit. |
| B7 | Services grouped by category | One ledger with a category column | All rows fit; same reading order. |
| B7 | 212 command ticks | Density bands | 212 ticks are not drawable at this width. |
| B8 | "Helpers and MCP servers" | "Tools it ran" and "Connected tools (MCP servers)" | Copy-guide vocabulary. No Files lane at 4×. |
| B9 | Category group headers | Categories as a left column; "By actor" not drawn | Twelve rows fit. |
| B10 | Inspector 320 px in B5, full pane or sheet here | 640 px pane, two-column sections, actions pinned | Decision stays above the fold. Rate chart and the Stop action are not drawn. |
| B11 | Time range and search in the toolbar | Replaced by the capture filter bar | One filter at a time. |
| B12 | One stacked column | Sections two-up with an in-page index; permissions sorted worth-a-look first | The Permissions table starts above the fold. |
| B15 | Sheet or pane | Full pane | Changes apply at once and history gives undo; nothing modal. |
| B18 | Separate Actions section | "Set a scope" in the header, "Revoke in System Settings" in each row | The action sits beside the thing it acts on. |
| C4 | One Resume | Also a Resume per row | Convenience; decide. |
| E4 | Mode as in B14 | Compact one-line rows | Settings density. |
| E5 | "What leaves this Mac (update checks only)" | Two items: app update checks and registry updates | E6's registry toggle is also a download, so "only" would not be true. |
| F | Empty: at most one action | Several Empty states have no action | Sight finds things by itself; there is nothing to do. |
| X5 | — | Adds a "Content delivery" category | Proposal, this artboard only. |
| P13 | Stopped octagon for 10 seconds | Skipped; the meter goes straight to review waiting | A static prototype has no timer. |

### From `copy-guide.md`

- **Signal order.** "The hold, in full" lists the credentials read last; the spec says strongest first. The design puts it first everywhere.
- **Clock.** Section 8 puts "now" at 10:02 and the hold at 09:40 with a 24-second countdown. Hold screens are set at 09:40, everything else at 10:02. On 10:02 screens the 09:40 line reads "Stopped: … You kept it stopped."
- **New strings** written in the copy-guide voice, to review and add: consequence captions on the hold choices; "Paused"; "Sees use" and "Grant only"; "Tools it ran"; "Allowed" as the status of an app that has no scope; the offline, empty and loading sentences on the F sheets; all onboarding and settings captions.
- **"Protected folder"** appears on D8 and in the B18 spec as the macOS term. It is not the banned "protected" claim.
- **Sample hosts.** The frames show `files.drop-example.net` and `telemetry.toolchain-example.io`; the documents and demo mode use `files.drop.example` and `telemetry.toolchain.example`, because sample data should not point at a name a stranger can own (decision #27, M0-18).
- **The read's time.** Frame B12 shows the read of the credentials file at 09:40. The read happened at 09:39:55, and a clock time drops the seconds, so the documents and the product show 09:39 (copy guide §8). The frames are not edited (decision #27 d).
- **Filter text.** Frame X4 shows `actor:"Claude Code" and sent > 100KB`; the filter language writes it `actor:"Claude Code" sent:>100KB`. Frame B5's completion list offers `version:`, which is `tls:` in the language (`../../engineering/filter-language.md` §3, M4-03).

## 7. Open questions

For the owner:

1. **Two-line row height:** 44 px (Glance) or 56 px (B6)?
2. **Signal weights:** B10 shows numbers (0.46, 0.31, 0.23, invented); P13 shows the words Strong, Medium, Light. Words are safer against reading as a threat score. Pick one.
3. **Update host and versions** on E1, E5, E6 are placeholders (`16xbrains.com`, `0.1.0`).
4. **"Content delivery"** as an eighth destination category (X5).
5. **Per-row Resume** while paused (C4).
6. **Increase Contrast status colours** (section 4).

For engineering:

1. **What is known at hold time?** B10 shows a certificate and a TLS version, which means the handshake ran. "Held before any data left" needs an exact definition, and the hold copy must match it. The frame says "11 packets, setup only".
2. **Menu bar at true size.** The fused 7 px signal was reasoned from the pixel grid, never seen in a real menu bar. Check at 1× and 2× on light, dark and tinted bars.
3. **Glass at the clear end.** In the mock-up, dark theme over a bright wallpaper puts sidebar labels near 3.9:1. The system material should handle it; confirm on device.
4. **Hold prompt behaviour** that HTML cannot show: it must not take keyboard focus and has no default button.
5. **B5:** Time and Actor stay pinned while ten more columns scroll sideways. Confirm this is workable in a native table.
6. **Not drawn:** B9 "By actor", the B10 rate chart, hover and focus states generally, drag-to-select on the B7 timeline, reorder in E2.

## 8. Behaviour the frames cannot show

- Depth changes expand in place: the 36 px sentence row never moves, detail appears under it at the same left edge, about 200 ms, no bounce. Reduce Motion: cut. (S1, P13)
- Held pulses once on appearing, then holds still. Stopped shows 10 seconds, then becomes review waiting. (A1)
- Hover a Glance row to reveal Pause; every hover action also needs a keyboard path and a context-menu entry. (A3)
- Turning the depth dial closes the inspector, because the inspector is a 16× surface. (P13)
- The B7 hover sentence follows the pointer; dragging selects a range and filters everything below.
- Skeleton rows last under a second and hold final sizes; group headers stick while rows scroll; ten-thousand-row lists are virtualized. (F, X4, X5)
- Undo bars follow every review and exposure action. (B14, B13)

## 9. For P15: edits to make to the documents

`design-system/tokens.json`
- Add `size-row-2` once its value is decided.
- Optionally record the Increase Contrast mapping.

`design-system/README.md`
- §3: attention states fuse the bottom-right four cells; protection off is one slash across the mark; the recording dot is template colour.
- §4: accent is never a button colour; in-scope is drawn neutral; paused is neutral.
- §6: the popover is a glass rim around solid content.
- §7: depth dial glyphs; no pictograms for camera, screen or microphone.

`screen-spec.md`
- Apply the table in section 6, by ID. Add A0, S1, P13 and X1 to X5 as artboards. Rename C1 to the sentence-first layout.

`copy-guide.md`
- Reorder "The hold, in full". State the two clock times. Add the new strings from section 6.

`../../HANDOFF.md` §4
- Links from section 1, directions from section 3, tokens from section 4, states from section 5, departures from section 6.

## 10. Sample values added during design

Illustrative only, like `copy-guide.md` §8. They extend that data so screens agree with each other. Totals match the copy-guide table.

Claude Code session, `acme-api`, started 09:12:

| Service | Host | Sent | Received | Connections | First seen | Status |
|---|---|---|---|---|---|---|
| npm | `registry.npmjs.org` | 120 KB | 38 MB | 41 | 09:14 | In scope |
| GitHub | `github.com` and two more | 2.1 MB | 14 MB | 23 | 09:13 | In scope |
| Anthropic | `api.anthropic.com` | 940 KB | 6.2 MB | 118 | 09:12 | In scope |
| PyPI | `pypi.org`, `files.pythonhosted.org` | 40 KB | 2.1 MB | 6 | 09:21 | In scope |
| Acme staging | `staging.acme-api.example` | 180 KB | 520 KB | 12 | 09:18 | In scope |
| Postgres on this Mac | `127.0.0.1:5432` | 12 KB | 96 KB | 9 | 09:16 | In scope |
| Toolchain telemetry | `telemetry.toolchain.example` | 8 KB | 2 KB | 1 | 09:26 | New, noted |
| Not recognized | `files.drop.example` | 0 of 1.2 MB | 0 | 1 | 09:40 | Held, then stopped by the person |

The held connection: `curl` PID 48213, started by `zsh` 48190 ← `node` 47102 ← Terminal 611; address `203.0.113.77:443`; TLS 1.3, ALPN `h2`; certificate issuer "Example Trust CA" (invented); held at 09:40:07.412.

Review queue (the Scopes count of 3): Toolchain telemetry (New); `files.drop.example` (stopped by the person); Codex → `203.0.113.42` (stopped, outside its scope, 08:31).

Everything else that was invented is listed in the note beside its artboard on the canvas, and in `canvas.json` under `annotations`. Addresses for unrecognized destinations use documentation ranges and reserved example domains only.

## 11. Reading an artboard file

- The design is everything inside `<x-dc>`. The `<script type="text/x-dc">` block at the end only feeds repeated rows, light and dark pairs, and the few interactive artboards (A3, P13).
- **Tokens:** a colour is always `var(--token)` or a class from `sight.css` (`ink2`, `bg1`, `c-warn`, `chip danger`). Type is always a `t-*` class named after the token style (`t-heading`, `t-data-s`). Spacing is inline and on the 4 px grid.
- **Themes:** a wrapper carries `sight light` or `sight dark`. Pairs are one screen written once and repeated for both; the artboard is then twice as wide. `sight ic` is Increase Contrast.
- **Chrome:** `win`, `side`, `tbar`, `view` are the main window; `pop` with `in` is the popover; `panel` and `sheet` are solid floating surfaces; `mbar` is the menu bar; `wall` is the wallpaper stand-in.
- **The mark:** `m16` holds sixteen `<i>` cells in row order (CPU, memory, network, agents). `on` lights a cell; `sig ring`, `sig hold` and `sig stop` are the fused signal; `hollow` is paused; `off` on the mark is protection off.
- **Stand-ins:** `app` tiles with two letters replace real app icons, `g …` glyphs replace SF Symbols, `ph` blocks are other apps' menu bar items.
- The index of artboards is `README.md`; frames and notes are in `canvas.json`.

## 12. Follow-up: step P15 (3 December 2026)

Added after the record above, which is left as written.

**Decisions.** The owner accepted this handoff as the final design (decision #5 in `../../decisions.md`). Decision #6 settled the six owner questions in section 7: (1) two-line rows use one token, `size-row-2` = 44 px, B6 included, since its content fits at that height; (2) signal strength is shown in words (Strong, Medium, Light), never as numbers, so B10's numeric weights are not built; (3) the update host and versions stay placeholders until M6; (4) Content delivery is a destination category; (5) the per-row Resume on C4 is kept; (6) the Increase Contrast status colours are settled in the M6 accessibility audit. The engineering questions in section 7 stay open; `../screen-spec.md` notes each one at the artboard it concerns.

**The canvas and `_runtime/`.** The canvas linked in section 1 is private to the owner; the files in this folder are the public reference. `_runtime/` is not in the repository (decision #7), so the viewing steps in section 1 apply only to a copy that has its runtime. `README.md` in this folder says how to read the artboards without it.

**What P15 applied** (section 9, for the files in `docs/design/`):

- `design-system/tokens.json`: added `size-row-2` (44 px) and an `increaseContrast` section recording the section 4 mapping with existing values only. No existing value changed.
- `design-system/README.md`: section 3 (the fused signal, one slash for protection off, the recording dot in template color), section 4 (accent never a button color, in scope and paused drawn neutral, Increase Contrast), section 6 (the popover's glass rim, `size-row-2`), section 7 (depth dial glyphs, no pictograms for camera, screen or microphone, Content delivery).
- `screen-spec.md`: an index of all 69 artboards with file, themes and state; every row of section 6 applied at its artboard ID; 00, S1, P13, A0 and X1 to X5 added; C1 rewritten as the sentence-first layout; decisions #6 (b), (c) and (d) applied.
- `copy-guide.md`: "The hold, in full" ordered strongest signal first, with the strength words; the two clock times stated; the new strings listed in section 6 added, each naming the artboard it comes from.
- The section 9 item for `HANDOFF.md` §4 is outside `docs/design/` and is left to the lead agent.

**Differences found during P15 that section 6 does not list.** Recorded at the artboard in `../screen-spec.md`, or listed here for the UI ticket to settle:

- A3: the status sentence is split over two lines ("All quiet." and "2 agents working.").
- B2: the hold card keeps the header "Held: Claude Code wants to send data somewhere new" of the layout C1 did not choose, while A4 and C1 lead with the sentence.
- B3 and F2: the activity filter has no Agents chip.
- 00 and S1 draw "In scope" as an `ok` chip; every screen draws it neutral.
- B6, C4, C5 and F3: the Apps and macOS disclosure rows are drawn at 40 px, and B7 and X3 draw the Talked to ledger rows at 30 px. Neither is a token.
- Sample data: B6, C4 and C5 give Codex the "Coding agent scope" with 8 services and Cursor 9, while B14 and F6 give Codex the Model only preset with 2 services and Cursor 8.
- `tokens.json` still lists links in the usage note of `accent`, while the design draws text links in `ink` with an underline.

**Differences found while building demo mode (M0-13).** Demo mode follows `../copy-guide.md` §8 in each case:

- B9 gives Codex a new address that was stopped, while §8 says Codex reached no new service.
- B6 says 12 apps, while §8 names five.
- B9 lists Postgres under "Your own services", while §8 says "This Mac only".
- §8 counts 14 services for Claude Code and names eight (B8 says "8 of 14"). Demo mode fills in the other six as hosts under reserved `.example` names (`cdn.static-assets.example` and five more, `../../engineering/views.md` §13.9).

**A departure for 1.0: Network by program (24 December 2026, decision #183).** Built (`../../engineering/views.md` §15.9), and to be shown to the owner on screen. B9 draws Network by destination, in groups of services. On a live day of 1.0 Sight has no names and no amounts, so the page lists programs instead. No frame draws it. It is built from parts the design has:

- A row for each program, with how many addresses it was connected to and the newest two or three of them under it, and when it was last seen connected. A row with more opens in place. An address shows at 1× here because it is all that Sight knows, as B9 already shows the host of an unrecognized destination.
- This Mac's own ports are one row. It is not in the count of addresses.
- Category, Data today and Status have no column, and neither has any other that would say one thing in every row. What the day's source covers decides it, never what the rows hold.
- Above the list, the day's sentence counts the different addresses, and one line each says why there are no names and no amounts. Under it, "Covers" with "Your processes", as the lists of top users have it (decision #33).

B9 as it is drawn stays for the sample day, and for 1.1.
