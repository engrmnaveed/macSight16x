# 16x Sight — vision

Why this product exists, what it is and is not, and how to decide when the plan does not say. Everyone working on 16x Sight, human or agent, reads this first. Requirements are in `PRD.md`. This document outranks them: if a requirement stops serving the vision, the requirement changes.

## 1. Mission

**Put everything your Mac does in plain sight, and keep it there.**

So that access, once given, can be watched, questioned and taken back by anyone, not only by experts.

## 2. The gap

A Mac asks before it hands over something sensitive: the camera, the microphone, your files, control of the computer. That question is asked once. After the yes, the system gives little account of what is done with it.

- There is no built-in report on a Mac that says which app used a permission, when, and how much. Apple's App Privacy Report answers that question on iPhone and iPad.
- An app that may reach the internet may reach any of it. Nothing built in shows where your data goes.
- A permission granted in a hurry stays granted. Nothing reminds you it is there, or tells you it has never been used.

Sources, and what still needs confirming on current macOS, are in `landscape.md` §2.

That gap used to be tolerable, because apps came from known developers and did roughly what they said. It no longer is. AI agents and always-on bots act on their own initiative, run other tools, and inherit every permission, key and login of the person who started them. People approve access quickly so that work can continue, and then have no way to go back and see what was done with it.

**16x Sight fills that gap. It is the account of what happens after the yes.**

## 3. The role

> macOS is the authority. The decision is yours. Sight is the guard that stays at its post.

- **It does not replace macOS security.** Permissions, Gatekeeper and the system's own protections stay in charge. Sight never grants a permission and never presents itself as the system.
- **It does not decide for you.** It shows, explains, and holds the limits you set. Where it must act alone, because you are away and something risky is leaving, it takes the cautious option and tells you.
- **It is always there.** It watches every app, agent and bot the same way, itself included, and keeps a record you can go back to.
- **It is a helper, not a guarantee.** It gives you better oversight of your own Mac and does its best to assist. It will miss things, and it says where.

What the guard does, in four verbs:

| | |
|---|---|
| **See** | Attribute every connection, and every observable use of a permission, to whoever is behind it |
| **Remember** | Keep a local record, so that "what did it do while I was away?" has an answer |
| **Tell** | Say it in plain sentences first, with the full technical truth underneath |
| **Hold** | Enforce the limits the person sets, pause what is new and risky, stop on request |

The aim is to make abuse of a permission **hard to do unnoticed and easy to stop**. It cannot be made impossible, and the product never claims that it is. `../engineering/security-privacy.md` §3 lists what a determined program can still do. Saying so plainly is part of the product.

## 4. Scope

Three rings. Each depends on the one inside it.

| Ring | What | Why it is in the product |
|---|---|---|
| **1. Vitals** | CPU, memory, disk, network, battery, temperatures, in the menu bar | The everyday reason to keep it running. A guard nobody opens protects nothing |
| **2. Activity** | Who is talking to whom: every connection attributed to an app, agent, bot or the system, down to packets on request | Most abuse of access ends in a connection |
| **3. Accountability** | What each actor has been granted and how it is using it: permissions, files, keys, connected tools, exposure, startup items. Limits per actor | This is the gap itself |

Rings 2 and 3 are the product. Ring 1 earns the place in the menu bar.

Outside the scope, permanently:

- **Watching people.** No screen contents, keystrokes, messages or browsing history. No hidden mode. No reporting to anyone but the person at the Mac.
- Replacing antivirus or a sandbox.
- Anything that needs the person's data to leave the Mac.

## 5. Why it is open source

- **A guard has to be inspectable.** A tool that sees every connection and runs with system privileges is itself a large grant of trust. Asking people to make that grant blind would repeat the problem the product exists to solve. The code, the data files and the build process are in plain sight too.
- **The knowledge improves faster in the open.** Recognizing agents and naming services is a community-sized job.
- **We are our own first users.** The maintainer will run 16x Sight while building other apps and services, to check what they do before anyone else has to ask.
- **It keeps up better.** The product depends on what Apple allows. When macOS changes, people who rely on the product can see what broke and help fix it.
- **Trust is the return.** If people value it, they can support it. If nobody pays, the work still earns the standing that the maintainer's later products will rest on.

Commitments that follow from this:

1. Free and complete. No protection feature is held back for a paid tier.
2. No telemetry, no accounts, no advertising, no sale of data.
3. Every component that ships is in the public repository.
4. Support is voluntary, and it never buys influence over what the product reports or how a service is labeled.

The license is Apache-2.0. How the project is run day to day is in `open-source.md`.

## 6. Who it is for

Anyone with a Mac who has given software more access than they can keep track of: developers running coding agents, people running an always-on bot, and non-technical owners whose machine was set up by someone else. The non-technical owner is the hardest reader to serve, and the design is judged by whether it serves them. Detail in `PRD.md` §3.

## 7. What success looks like

- People leave protection on, because it is quiet and has not been wrong in ways that cost them.
- Someone non-technical can say what an agent did yesterday.
- Outside contributors keep the list of agents and services current.
- It has caught something in the maintainer's own products.
- When people discuss what a well-behaved Mac app should do with its permissions, they point to what 16x Sight shows.

## 8. Deciding when the plan does not say

Choose the left side.

| Prefer | Over |
|---|---|
| Visible | Hidden, even when hidden is tidier |
| Plain words | Clever or technical ones |
| The person's decision | Ours |
| On this Mac | In a cloud |
| A small core that can be read in an afternoon | More features in privileged code |
| An honest "we cannot see this" | An implied "you are covered" |
| Open | Closed, including formats, data and process |
| Calm | Urgent |

If two of these pull against each other, the first four win, in that order.

## 9. The name

**16x** is the deepest level of the depth dial (1×, 4×, 16×) and the sixteen cells of the menu bar meter.

**Sight** is what the product gives. It also supplies words for what the product does with it: oversight (your own watch over what software does on your Mac), insight (understanding what you see), hindsight (going back over what happened), foresight (noticing early), and "in plain sight", which is both the promise to the person and the standard the project holds itself to.

## 10. Record of owner decisions on the vision

| Date | Decision |
|---|---|
| 3 Dec 2026 | Name: 16x Sight. Open source with voluntary support only |
| 3 Dec 2026 | The product is a helper that gives the person better oversight. It never claims abuse is impossible |
| 3 Dec 2026 | Nothing hidden: it watches software, never people; no hidden mode; no telemetry; no paid tier; no paid labels |
| 3 Dec 2026 | License: Apache-2.0 |
| 24 Dec 2026 | 16x Sight is made, maintained and signed by Muhammad Naveed, and affiliated with 16xBrains, which shows it in its portfolio |
