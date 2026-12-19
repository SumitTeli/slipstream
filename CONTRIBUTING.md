# Contributing to Slipstream

Thanks for helping. This page explains how Slipstream is put together, the rules every change follows and why, and step-by-step recipes for the most common changes.

The most useful thing you can send is a bug report with **the exact words you said**, **what was on screen** and **what Slipstream did**. See [Reporting a bug](#reporting-a-bug).

---

## The idea in one paragraph

Slipstream is a fast bridge between an AI model and the Mac. The model does the thinking. Slipstream's job is to give it a full, accurate and quick picture of what is on screen, to do exactly what it says (after the safety rules) and to check that it worked. When Slipstream gets something wrong, the fix is almost always better context, a better check or a better wait. It is never a special case for one site.

---

## Rules for every change

### 1. Nothing for one site, app or game

**Why:** a special case fixes one site today and breaks quietly when that site changes. It also teaches the project to patch symptoms. Thousands of apps and sites exist, and only general fixes scale to them.

**How:** when something fails on one site, ask what was missing in general.

| Symptom | Bad fix | Good fix |
|---|---|---|
| "open scribble" lands on a page that does not exist | Map "scribble" to skribbl.io | After opening an address, read the live page and catch the browser's own error page, so the model tries again |
| A game's text box is not found | Hard-code the box's position | Read the control from the accessibility tree, or give the model the part of the page it needs |
| A watch on one site keeps acting on the next site | Stop watches when the user opens skribbl | A watch belongs to the site where it started, and pauses on any other |
| The model types too early | Add a 2-second sleep | Wait for the screen to settle (`Agent.ready`), which ends as soon as it is ready |

A pull request that names a specific site, app or game in product code (not in tests or docs) will be asked to find the general cause.

### 2. Safety rules stay local and on by default

**Why:** a safety rule that needs a model call can be talked around, can time out, and adds waiting. A rule that runs on the Mac decides in microseconds and the AI cannot change it.

**How:**
- Anything that **sends, deletes, buys, publishes, runs a command or quits an app** asks first, unless the user's own words asked for exactly that.
- Rules live in `Sources/SlipstreamCore` (`Gate`, `Risk`, `Remote`, `TypedLine`, `ShowOnly`, `Files`) and are pure functions you can test without a screen.
- **Every new rule comes with tests**, both what it must catch and what it must let through. A rule that asks too often trains people to click Allow without reading.
- Never weaken a rule to make a demo work. If a rule is wrong, show the case and fix the rule in general.
- Show Me Only mode refuses actions in code, whatever the model writes. Any new action must be refused there too (`ShowOnly`).

### 3. Nothing new leaves the Mac without saying so

**Why:** people let Slipstream see their screen and hear their voice. That trust depends on knowing exactly what goes where.

**How:**
- Voice is turned into text on the Mac and never sent. Keep it that way.
- If your change sends anything new (a new kind of text, a picture, a new service), update **"What leaves your Mac"** in the README and the first-run notice (`Disclosure`, `NoticeView`) in the same pull request.
- Keys are stored in the Keychain and go only to their own provider. Never log a key, a password field, or what the user said. `Metrics.event` takes names and short facts, never speech or screen text, and `Secrets.scrub` cleans anything that might carry a secret.
- Tests that run against a fake server write their logs to a temporary folder (`SLIPSTREAM_LOG_DIR`), never into the user's own log.

### 4. Faster or equal

**Why:** speed is the point. Every extra wait between speaking and acting is felt.

**How:**
- On the path from speech to action, prefer work that runs **while the user is still talking** or **at the same time** as the model call.
- No fixed sleeps. Wait for an event (the screen settled, the page loaded, the control appeared) with a time limit.
- If a change could add waiting, measure it: `Slipstream stats` shows your own p50 and p95, and `Metrics.log` records named timings.
- A check that runs after every step must stop at the first moment things look right.

### 5. Small pull requests, with tests

Keep each pull request to one change. Run `scripts/test.sh` first. By sending a pull request you agree it is released under the MIT license.

---

## How the code is laid out

Two modules:

- **`Sources/SlipstreamCore`**: pure logic with no screen, mouse or microphone. Everything here can be unit-tested, and most new logic belongs here.
- **`Sources/Slipstream`**: the app and the command line. The code that touches macOS (accessibility, screen capture, events, speech, windows).

### SlipstreamCore

| File | What it does |
|---|---|
| `Action.swift` | Every action the agent can take, and the strict parser for model output |
| `Plan.swift` | The fast lane's one-line-per-step script and its parser |
| `Instant.swift`, `Quick.swift` | Requests handled with no model at all ("scroll down", "close Brave", "go to github.com") |
| `Talk.swift`, `Quiet.swift`, `Ears.swift` | Which part of a sentence is finished and can run while the user is still talking |
| `Gate.swift`, `Risk.swift`, `Remote.swift`, `TypedLine.swift` | Safety: what asks first, what is refused |
| `ShowOnly.swift` | Show Me Only mode, refused in code |
| `Check.swift` | After a step, did it visibly work? (wrong site, error page, nothing changed) |
| `Watch.swift` | Standing instructions ("tell me when…", "press Skip whenever…") |
| `Files.swift` | Finding and naming files the way people say them; never deletes |
| `Providers.swift`, `ChatGPTPlan.swift`, `Trouble.swift` | Choosing the AI, and plain-language errors from it |
| `History.swift`, `Journal.swift` | Conversation memory and the History window's data |
| `Update.swift`, `UpdateInstall.swift` | Signed updates: check, download, verify, swap, roll back |
| `ShownText.swift`, `Page.swift`, `Passage.swift` | Turning screen text into what the model is shown |
| `Mask.swift` | Blacking out password fields before a picture leaves the Mac |

### Slipstream (app)

| File | What it does |
|---|---|
| `Agent.swift` | The main loop: read the screen, ask the model, act on each step as it streams in, check, repeat. Also the watcher |
| `Planner.swift` | The fast lane: a small text-only request that often acts without a screenshot |
| `Claude.swift`, `Codex.swift` | Talking to the AI providers, and the tool definitions |
| `Elements.swift` | Reading controls and text from the accessibility tree; moving windows |
| `Hands.swift`, `Work.swift` | Performing actions: clicks, typing, keys, apps, files |
| `Screen.swift` | Keeps the newest frame in memory |
| `Speech.swift`, `Mic.swift` | On-device speech to text |
| `App.swift`, `Pill.swift`, `InkView.swift`, `Arrow.swift` | The menu bar app, the drop and bar, drawing on screen |
| `main.swift` | The command line (`run`, `check`, `bench`, `stats`, `shots`) |

### The life of one request

1. **Speech** (`Speech`) turns sound into words on the Mac, while the user talks.
2. **Talk** decides which finished parts of the sentence can run now.
3. **Instant / Quick** handle everyday commands with no model.
4. Otherwise the **fast lane** (`Planner`) sends a short text-only description of the window (controls and text from `Elements`) and gets back a few plan lines.
5. If it needs to see, the **full agent** sends a screenshot and works step by step with tool calls.
6. Every action passes the **Gate** (safety), then **Hands** performs it.
7. **Check** looks again and, if something visibly went wrong, the model gets one more try with the reason.

---

## Recipes

### Add a new action (a new thing Slipstream can do)

Use `move_window` as the example to follow.

1. **`Action.swift`**: add the case, its `summary`, and parse it in `ActionParser.parse` with strict input checks. Model output is untrusted: check every field and its range.
2. **`Plan.swift`**: add the plan line, add the verb to `verbs`, and decide whether it `moves` the screen (control numbers go stale after it).
3. **`Planner.swift`**: describe the line in the fast-lane prompt, in one plain sentence.
4. **`Claude.swift`**: add the tool definition for the full agent.
5. **`Hands.swift`**: perform it, and return a short plain result ("Moved to the right screen") or throw `ActionError` with a reason the model can act on.
6. **`Gate.swift`**: decide whether it asks first. The default is allow; anything that sends, deletes, buys or runs must ask.
7. **`ShowOnly.swift`**: Show Me Only must refuse it if it changes anything.
8. **Tests**: parsing (good and bad input), the gate decision, and Show Me Only.

### Add an everyday phrase that needs no model

Add it to `Instant.swift` and a test in `HeardShortcutTests` or a nearby suite. Only fixed computer vocabulary belongs here (keys, scrolling, tabs, windows): never a site's own words. Phrases in other languages are welcome.

### Add or change a safety rule

1. Write the tests first: cases it must catch and cases it must let through.
2. Put the rule in `SlipstreamCore` as a pure function.
3. Keep the question shown to the user short and specific ("Close all Chrome windows", not "Are you sure?").

### Add an AI provider

Add it to `Providers.swift` with its base address, whether it needs a key, and its fast and smart models. If it speaks the OpenAI-compatible chat format, nothing else is needed. Add a case to `scripts/provider_test.py`.

---

## Testing

| Level | Command | Needs |
|---|---|---|
| Unit tests | `scripts/test.sh` (`--filter Name` for one suite) | Nothing. Seconds |
| End to end, offline | `swift build`, then `python3 scripts/<name>_test.py .build/debug/Slipstream` for `loop`, `check`, `showonly`, `notes`, `file`, `typedline`, `freefall03`, `provider` | Nothing: a fake AI server stands in |
| Dry run | `.build/debug/Slipstream run --dry-run "request"` | Your key; shows the first steps without doing them |
| Real screen | `scripts/screen_test.py`, `scripts/reflex_bench.py` | Takes over the screen and mouse; costs a few cents |

The unit tests and the offline end-to-end checks run on every push. Tests share a little state, so `scripts/test.sh` runs them one after another.

Anything that takes over the screen, mouse or microphone, or plays sound, must never run as part of the normal tests.

---

## Code style

- Comments say **why**, in plain words, not what the next line does.
- Names and messages are plain English. Errors tell the user or the model what to do next ("the window did not move; it may be full screen").
- Prefer a small pure function in `SlipstreamCore` with tests over logic buried in `Agent.swift`.
- No new dependencies without a strong reason. Today Slipstream uses only what ships with macOS.
- Code adapted from another project keeps its credit in a comment and in `THIRD_PARTY.md`.

---

## Pull request checklist

- [ ] One change, explained in a sentence or two
- [ ] Works for every site and app, not one
- [ ] Tests added or updated; `scripts/test.sh` passes
- [ ] The offline end-to-end checks still pass if you touched the agent loop
- [ ] Nothing new leaves the Mac, or the README and the first-run notice say what does
- [ ] No new waiting on the path from speech to action, or a measurement shows why it is worth it
- [ ] No keys, personal data or real user sentences in code, tests or logs

---

## Reporting a bug

Open an issue with:

1. **What you said or typed**, word for word (leave out anything private).
2. **What happened**, and what you expected.
3. **Slipstream version, macOS version, AI provider and model.**
4. **Log lines** from `~/Library/Application Support/Slipstream/events.log` around that time. Read them first and remove anything private.

Turning on "Keep a history" in Settings helps too: History shows each request, what Slipstream did and how long it took.

Security problems go privately through [SECURITY.md](SECURITY.md), never as a public issue.
