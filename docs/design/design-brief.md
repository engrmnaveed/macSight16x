# 16x Sight — design brief

Give this file to Claude Design first, together with `design-system/README.md` and `design-system/tokens.json`. The screen-by-screen detail is in `screen-spec.md`, wording and sample data in `copy-guide.md`, and the order to work in is in `claude-design-guide.md`.

**Status:** the design phase closed on 3 December 2026. The final design is in `handoff/`, with its record in `handoff/design-outcome.md`. This brief still states the intent the design was judged against.

## 1. The product in one paragraph

16x Sight is a native Mac app that lives in the menu bar. It shows how the Mac is doing (CPU, memory, disk, network, battery, temperatures) and, more importantly, who is doing what on it: which AI agents and bots are running, what they are connecting to, what they have access to, and whether anything needs a decision. It can also limit what each agent may reach. It has to make sense to someone who has never heard the word "port", and still satisfy an engineer who wants to see individual packets.

Its role is specific. macOS decides who gets a permission, and the person makes the decisions. Sight stands watch after the yes: it shows what was done with the access, keeps a record to go back to, and holds the limits the person set. The design must never make it look like the system, or like the one in charge. It is free and open source, and its promise is "everything your Mac does, in plain sight".

## 2. Who looks at it

| Person | Context | What a good design does for them |
|---|---|---|
| **Builder** | Developer with several agent sessions running, mid-task, glancing at the menu bar | Answers "all fine?" in under a second and "what did that session do?" in under ten |
| **Operator** | Checks on an always-on bot once a day | Shows today's story and whether the bot is exposed, without digging |
| **Owner** | Not technical; someone else set the agents up | Never shows a term they cannot act on; offers one safe choice |
| **Investigator** | Engineer chasing something odd | Gets out of the way and gives full detail, filters and export |

The Owner is the design's hardest test. If a screen works for the Owner at 1× and for the Investigator at 16×, it works.

## 3. Five ideas the design must make obvious

**1. Actors, not processes.** The unit on screen is a named actor with a recognizable icon: "Claude Code — working in acme-api". Processes, PIDs and binaries exist only at 16×. An agent's helpers (`curl`, `git`, `npm`) are shown as things the agent did, never as separate strangers.

**2. The depth dial: 1× · 4× · 16×.** One control, present in every view, sets how much detail is shown.

| Depth | Name | What it shows | Feels like |
|---|---|---|---|
| 1× | Glance | Sentences. One line per thing that happened | Reading a short note |
| 4× | Detail | Rows with who, where, how much, when | Reading a bank statement |
| 16× | Inspect | Connections, protocols, packets, raw values | Reading the instrument itself |

Going deeper expands the same item in place. It must feel like zooming into one thing, not opening a different app. This is also where the brand lives: 16× is the deepest level, and the name is the promise that it is there.

**3. Scopes, not popups.** Each agent has a scope: a short, readable list of what it may reach. The design should make a scope look like a guest list, not a firewall rule table. Most decisions are made by tidying a review queue afterwards. A prompt that interrupts is rare, and when it appears it must be the clearest screen in the product.

**4. Calm by default.** When nothing needs attention, the interface is neutral: no green wash, no badges, no counts. Color and movement are spent only on what is new, waiting, or stopped.

**5. After the grant.** For any app, one view should answer three questions: what has it been given, what has it done with it, and where does it talk to. Where the product cannot see a kind of use, the screen says so in plain words. An honest "not visible" is a designed state, not an error.

## 4. Surfaces to design

1. **Menu bar item**: the 16-cell meter (see the design system), plus optional separate items.
2. **Glance popover**: opens from the menu bar. The whole product in 360 px.
3. **Metric dropdowns**: one per separate menu bar item, in the manner of iStat Menus.
4. **Main window**: sidebar with seven sections: Now, Activity, Agents, Network, Access, Scopes, System.
5. **Moments**: the hold prompt, notifications, the daily digest, pause.
6. **Onboarding**: staged, earning each permission.
7. **Settings**.

## 5. Platform rules

- This is a native macOS app for macOS 26 and 27. Design with real Mac structure: a window with a sidebar and a unified toolbar, a popover anchored to the menu bar, sheets for focused tasks, a separate Settings window with tabs.
- Follow the current system look: Liquid Glass on chrome, larger window corner radii, edge-to-edge sidebar. People can set glass from clear to tinted, so show the chrome at both ends at least once.
- Light and dark themes for every screen that ships. Design dark first for the menu bar and popover (that is where they are seen most), light first for the main window.
- macOS 27 hides menu bar items that do not fit. The single combined item has to carry everything. Separate items are an option, never a requirement.
- Menus do not show icons by default. Menu items must read as text.
- Minimum window 960 × 620. Default 1180 × 760. Popover 360 wide, up to 640 tall, then it scrolls inside a fixed header and footer.
- Pointer and keyboard, not touch. Hover can reveal secondary actions, but every action also has a keyboard path and a visible place in a context menu.

## 6. Qualities to aim for

- **Legible at a glance.** The first thing the eye lands on is a sentence or a single number, not a grid of widgets.
- **Dense without being busy.** iStat Menus is the benchmark for how much a 360 px dropdown can hold. Use alignment, tabular numbers and restraint to get there.
- **Trustworthy.** Every claim on screen can be opened to its evidence. Show sources of truth (which rule, which signal, which packet).
- **Native.** Someone should assume Apple-level care: system font, system controls where they exist, system behaviors.
- **Distinct.** The 16-cell meter and the depth dial are the two things people should remember. Give them room and make them excellent.

## 7. What to avoid

The design system lists the visual don'ts. In product terms:

- No security theater: no threat scores out of 100, no "protected" badges, no shields.
- No eyes, cameras or other surveillance imagery. The name is about what you can see.
- Nothing that imitates a macOS permission prompt or system alert.
- No globe or world map as a primary view.
- No dashboard of equal-weight cards. Lead with the sentence, then evidence.
- No raw technical strings at 1× (host names, IP addresses, ports, PIDs, protocol names). They begin at 4×. The one exception is an unrecognized destination, where the host name is all we know.
- No modal that blocks the whole app except the hold prompt.
- No fake precision. If a name is hidden or a value is unknown, say so.

## 8. What "done" looks like

- Every artboard listed in `screen-spec.md` exists, named with its ID, in light and dark where marked.
- Empty, loading, error, very-little-data and very-much-data states exist for each list view.
- The core flow is a clickable prototype: menu bar → Glance → a held connection → decision → the agent's session at 1×, 4× and 16×.
- Design decisions are written as notes on the artboards, so engineering can read the intent.
- A person who has never seen the product can look at the Glance popover for five seconds and say whether anything needs them and who is involved.
