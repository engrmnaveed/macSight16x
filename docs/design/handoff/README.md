# 16x Sight — entire project

> This folder is the reference copy of the final design of 16x Sight, exported from the design canvas on 3 December 2026. It is reference only: the product is built natively in SwiftUI and AppKit, and nothing here is copied into the app. The index below was written by the export. Two notes were added afterwards, marked "Added": the `_runtime/` folder is not in this repository, and the Viewing section says what that means. The record of the design phase is `design-outcome.md`; the screen-by-screen spec is `../screen-spec.md`.

This project’s pages, files, and uploads as this browser tab had them at export.
Anything left out is listed below.

## Contents

### Start here

- `Main.dc.html` — 00 — Foundations
- `S1-Depth-study.dc.html` — S1 — Depth study
- `P13-Core-flow-prototype.dc.html` — P13 — Core flow prototype

### A · Menu bar and Glance

- `A0-Menu-bar-directions.dc.html` — A0 — Menu bar item, three directions
- `A1-Meter-states.dc.html` — A1 — Meter states
- `A2-Separate-items.dc.html` — A2 — Separate items
- `A3-Glance-calm.dc.html` — A3 — Glance, calm
- `A4-Glance-needs-you.dc.html` — A4 — Glance, needs you
- `A5-Glance-first-run.dc.html` — A5 — Glance, first run
- `A6a-Glance-paused.dc.html` — A6 — Glance, paused
- `A6b-Glance-protection-off.dc.html` — A6 — Glance, protection off
- `A7a-CPU-dropdown.dc.html` — A7a — CPU
- `A7b-Memory-dropdown.dc.html` — A7b — Memory
- `A7c-Network-dropdown.dc.html` — A7c — Network
- `A7d-Disk-dropdown.dc.html` — A7d — Disk
- `A7e-Battery-dropdown.dc.html` — A7e — Battery
- `A7f-Sensors-dropdown.dc.html` — A7f — Sensors

### B · Main window

- `B2-Now-needs-you.dc.html` — B2 — Now, needs you
- `B7-Agent-session-1x.dc.html` — B7 — Agent session at 1×
- `B10-Connection-inspector-16x.dc.html` — B10 — Connection inspector at 16×
- `B1-Now-calm.dc.html` — B1 — Now, calm
- `B3-Activity-1x.dc.html` — B3 — Activity at 1×
- `B4-Activity-4x.dc.html` — B4 — Activity at 4×
- `B5-Activity-16x.dc.html` — B5 — Activity at 16×
- `B6-Agents.dc.html` — B6 — Agents
- `B8-Agent-session-4x.dc.html` — B8 — Agent session at 4×
- `B9-Network-destinations.dc.html` — B9 — Network, destinations
- `B11-Capture-16x.dc.html` — B11 — Capture at 16×
- `B12-Access.dc.html` — B12 — Access
- `B13-Exposure-detail.dc.html` — B13 — Exposure detail
- `B14-Scopes-and-review.dc.html` — B14 — Scopes and review
- `B15-Scope-editor.dc.html` — B15 — Scope editor
- `B16-System.dc.html` — B16 — System
- `B17-CPU-detail.dc.html` — B17 — CPU detail
- `B18-Permission-detail.dc.html` — B18 — Permission detail

### C · Moments

- `C1a-Hold-prompt.dc.html` — C1 alt a — Hold prompt, by the book (not chosen)
- `C1b-Hold-prompt.dc.html` — C1 — Hold prompt (approved: sentence first)
- `C1c-Hold-prompt.dc.html` — C1 alt c — Hold prompt, path (not chosen)
- `C2-Notifications.dc.html` — C2 — Notifications
- `C3-Daily-digest.dc.html` — C3 — Daily digest
- `C4-Paused.dc.html` — C4 — Paused state
- `C5-Classify-agent.dc.html` — C5 — Classify a possible agent
- `C6-Protection-problem.dc.html` — C6 — Protection problem

### D · Onboarding

- `D1-Welcome.dc.html` — D1 — Welcome
- `D2-Vitals-are-live.dc.html` — D2 — Vitals are live
- `D3-See-connections.dc.html` — D3 — See connections
- `D4-Learning.dc.html` — D4 — Learning
- `D5-Meet-your-agents.dc.html` — D5 — Meet your agents
- `D6-Done.dc.html` — D6 — Done
- `D7-Recording-helper.dc.html` — D7 — Recording helper
- `D8-File-insights.dc.html` — D8 — File insights

### E · Settings

- `E1-General.dc.html` — E1 — General
- `E2-Menu-bar.dc.html` — E2 — Menu bar
- `E3-Notifications.dc.html` — E3 — Notifications
- `E4-Protection.dc.html` — E4 — Protection
- `E5-Privacy-and-data.dc.html` — E5 — Privacy and data
- `E6-Advanced.dc.html` — E6 — Advanced

### F · States

- `F1-Glance-states.dc.html` — F1 — Glance states
- `F2-Activity-states.dc.html` — F2 — Activity states
- `F3-Agents-states.dc.html` — F3 — Agents states
- `F4-Network-states.dc.html` — F4 — Network states
- `F5-Access-states.dc.html` — F5 — Access states
- `F6-Scopes-states.dc.html` — F6 — Scopes states
- `F7-System-states.dc.html` — F7 — System states

### X · Extremes

- `X1-Glance-extremes.dc.html` — X1 — Glance: glass clear, tinted, Increase Contrast
- `X2-Window-chrome-extremes.dc.html` — X2 — Now: glass clear, tinted, Increase Contrast
- `X3-Session-increase-contrast.dc.html` — X3 — Agent session with Increase Contrast
- `X4-Activity-ten-thousand-rows.dc.html` — X4 — Activity at 16×, ten thousand rows
- `X5-Network-ten-thousand-rows.dc.html` — X5 — Network, ten thousand rows

### Other files

- `canvas.json` — the canvas: its pages, where each artboard sits, its notes and shapes
- `sight.css`
- `_runtime/` — what runs the pages in a browser; not part of the design. **Added: not in this repository.** It is third-party browser code that is not part of the design and carries no license the project can pass on (decision #7 in `../../decisions.md`).

## Viewing

To view a page, start a local web server in this folder (for example `python3 -m http.server`), then open an artboard’s `.dc.html` file through it. Opening the file directly may not work, because some browsers block its scripts.

**Added: what this means without `_runtime/`.** The instructions above need the runtime, so they do not work as written in a copy of this repository. Each `.dc.html` file loads three scripts from `./_runtime/`. In 31 of the 69 artboards those scripts draw part of the page: the repeated rows, the light and dark pairs and the theme of each pair (without it no token colors apply), and the two interactive artboards (A3, P13). These do not render as designed without the runtime. The other 38 are plain markup with a fixed theme, styled by `sight.css`; they have not been checked in a browser without the runtime. Either way, read the files as source: the design is everything inside `<x-dc>`, styled by the classes and token variables in `sight.css`, and `design-outcome.md` §11 explains how to read one. The size, title and page of every artboard are in `canvas.json`, and the design notes beside each artboard are under `annotations` in the same file. People with access to the design canvas can view the rendered artboards there.

## Left out of this export

The export never includes hidden files (files whose names start with a dot) or
files the editor keeps for its own use.
