<div align="center">

<img src="docs/images/banner.jpg" alt="Slipstream: Talk to your Mac. It does the work." width="100%">

Hold a key, say what you want, and Slipstream clicks, types, opens apps and finds files for you, using the AI you choose.
Free, open source, and your voice never leaves your Mac.

[![License: MIT](https://img.shields.io/badge/license-MIT-3FE0B0?style=flat-square)](LICENSE)
![macOS 26](https://img.shields.io/badge/macOS-26%2B-black?logo=apple&style=flat-square)
![Apple silicon](https://img.shields.io/badge/Apple%20silicon-arm64-555?style=flat-square)
![Swift 6](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white&style=flat-square)
[![Tests](https://github.com/SumitTeli/slipstream/actions/workflows/test.yml/badge.svg)](https://github.com/SumitTeli/slipstream/actions/workflows/test.yml)

[Install](#install) · [What it can do](#what-it-can-do) · [Compared](#slipstream-compared) · [FAQ](#faq) · [How it works](#how-it-works) · [Privacy](#what-leaves-your-mac) · [Safety](#safety) · [Contributing](CONTRIBUTING.md)

</div>

<p align="center">
  <img src="docs/images/demo-hero.gif" width="880" alt="Four real requests: Slipstream plays skribbl.io, finds flights to Tokyo, filters to nonstop, and draws a diagram in Excalidraw.">
  <br><sub><i>Real runs, one sentence each: "Play Skribbl." "Find flights to Tokyo next Friday." "Only nonstop." "Draw how a website works."</i></sub>
</p>

## Just say it

> **"Open YouTube and play some lo-fi."**
> **"Make a folder called Trip on my desktop and open it in VS Code."**
> **"Reply to Anna and say I'll be ten minutes late."** *(it asks before sending)*
> **"Move this window to the right screen."**
> **"Show me how to export this as a PDF."** *(it points, you click)*
> **"Tell me when the download finishes."**
> **"Keep score of this game."**

<table>
<tr>
<td width="50%" align="center"><img src="docs/images/demo-flights.gif" alt="Slipstream opening Google Flights from Los Angeles to Tokyo and filtering to nonstop flights"><br><sub><i>"Find flights to Tokyo next Friday." then "Only nonstop."</i></sub></td>
<td width="50%" align="center"><img src="docs/images/demo-diagram.gif" alt="Slipstream drawing a browser, server and database diagram in Excalidraw, then coloring each box"><br><sub><i>"Draw how a website works." then "Give each box a different color."</i></sub></td>
</tr>
</table>

<table>
<tr>
<td width="50%" align="center"><img src="docs/images/demo-2048.gif" alt="Slipstream playing 2048 by itself"><br><sub><i>"Go to 2048 and play by yourself." (6x speed)</i></sub></td>
<td width="50%" valign="middle">

**It keeps going on its own.** Ask it to play, watch or keep score, and it keeps looking at the screen and acting until you say stop. Move the mouse or press a key at any time and it hands control straight back to you.

</td>
</tr>
<tr>
<td valign="middle">

**It reads what is on screen and acts on it.** Here it opens TypeRacer, joins a race, waits out the countdown and types the passage it reads. (TypeRacer's bot check then rejects the race, as it should: the typing is far too fast for a person.)

</td>
<td align="center"><img src="docs/images/demo-typeracer.gif" alt="Slipstream opening TypeRacer, joining a race and typing the passage"><br><sub><i>"Open TypeRacer in Chrome." "Enter a race and play." (countdown sped up)</i></sub></td>
</tr>
</table>

---

## What it can do

<table>
<tr>
<td width="50%" valign="top">

### ⚡ Fast
Everyday requests (scroll, close, next tab, go to a site, click Save) run on the Mac with no AI call at all. Others go to a small text-only fast lane in about 0.4 s, and actions start **while you are still talking**.

</td>
<td width="50%" valign="top">

### 🧠 Any AI you like
Claude, OpenAI, Gemini, Groq, OpenRouter, DeepSeek, Ollama or LM Studio on your own Mac, any compatible server, or your ChatGPT plan. Your key, your choice, kept in your Keychain.

</td>
</tr>
<tr>
<td valign="top">

### 🎓 Teach mode
"Show me how…" draws a numbered box on the next thing to click and waits for you. **Show Me Only** mode never clicks or types at all.

</td>
<td valign="top">

### 👀 It watches for you
"Press Skip whenever it appears." "Tell me when it's done." "Keep score." Simple watches run on the Mac for free; ones that need judgment look about once a second.

</td>
</tr>
<tr>
<td valign="top">

### 🛡️ Asks before anything risky
Send, Delete, Buy, Publish, quitting apps and running commands always ask first. It never types into password fields. Rules run on the Mac, not in the AI.

</td>
<td valign="top">

### ✏️ Draws on your screen

<p align="center"><img src="docs/images/demo-draw.gif" width="640" alt="Slipstream drawing three blue waves in a live skribbl.io game"><br><sub><i>"Draw the ocean." in a live skribbl.io game.</i></sub></p>
Labels, arrows, circles, notes, whole pictures. Labels on a moving thing follow it.

</td>
</tr>
</table>

---

## Slipstream compared

<p align="center"><img src="docs/images/compared.png" width="900" alt="Slipstream, OpenAI Skydive, DeskDive and Freefall compared on open source, AI models, voice, instant commands, coding agents, platforms and price."></p>

| | Slipstream | OpenAI Skydive | DeskDive | Freefall |
|---|---|---|---|---|
| Open source | Yes, MIT | No | Yes, MIT or Apache-2.0 | Yes, MIT |
| Models | Claude, OpenAI, Gemini, Groq, OpenRouter, DeepSeek, Ollama, LM Studio, any compatible server, or your ChatGPT plan | OpenAI only | Any: DeepSeek, Gemini, Ollama, Anthropic, any OpenAI-compatible server | OpenAI, Anthropic, Gemini, OpenRouter, local |
| Your voice | Turned into text on the Mac, never sent | — | Realtime voice APIs, or Whisper you run yourself | Sent to a speech service unless a local speech model is picked |
| Everyday commands with no AI call | Yes ("scroll down", "close Brave", "next tab") | — | Yes | Yes |
| Works with coding agents (MCP) | Not yet | — | Yes: Claude Code, Codex, OpenCode, Cursor | — |
| Platforms | macOS 26, Apple silicon | macOS | macOS, Windows, Linux | macOS; Windows and Linux in preview |
| Price | Free, you pay your model usage | ChatGPT Pro | Free, you pay your model usage | Free, you pay your model usage |

As each project describes itself, December 2026. "—" means we could not check it.

**Respect to everyone building in this space.** [DeskDive](https://github.com/lymvista/DeskDive) and [Freefall](https://github.com/walidboulanouar/freefall) are open source projects made with a lot of care, and Slipstream learned from both: its instant-command grammar and safety checks follow Freefall, and its unchanged-screen check follows DeskDive. If one of them fits you better, use it. More open tools means more people get to use their computer this way.

---

## Install

**One line** (checks the download against the release checksum, then installs into Applications):

```bash
curl -fsSL https://raw.githubusercontent.com/SumitTeli/slipstream/main/scripts/install.sh | bash
```

**Or download** `Slipstream-x.y.z.zip` from [Releases](../../releases), unzip it and drag Slipstream to Applications. Slipstream is not signed with a paid Apple Developer ID, so macOS blocks the first open:

1. Open Slipstream once. macOS says it cannot check it. Click Done.
2. Open System Settings > Privacy & Security, scroll down and click **Open Anyway**.

You only do this once. You can compare the zip with `SHA256SUMS` from the same release: `shasum -a 256 -c SHA256SUMS`.

**Or build it yourself** (needs Xcode or the Command Line Tools, Swift 6.3):

```bash
git clone https://github.com/SumitTeli/slipstream && cd slipstream
./scripts/app.sh
open build/Slipstream.app
```

### Permissions

On first start Slipstream asks for:

| Permission | Why |
|---|---|
| Microphone | To hear you. Speech is turned into text on the Mac; the sound never leaves it. |
| Speech Recognition | The Mac's own on-device speech-to-text. |
| Accessibility | To read the names of buttons and fields and to click and type for you. |
| Screen Recording | To look at the screen when the words on it are not enough. |

Because releases are not signed with a Developer ID, macOS may ask for these again after an update. Builds you make yourself keep them.

### Install with an AI agent

An AI coding agent (Claude Code, Codex, Cursor) can install Slipstream for you with the one-line command above, or build it from source. Only you can grant the permissions, and they must go to **Slipstream**. Permission given to Terminal, VS Code or the agent itself does nothing for Slipstream.app.

---

## How it works

<p align="center"><img src="docs/images/how-it-works.png" width="900" alt="How Slipstream works: you talk, speech becomes text on your Mac, then an everyday command runs at once, a fast text-only lane handles most requests, and a full agent with a screenshot handles the rest; local safety rules check each step; Slipstream clicks, types and checks it worked."></p>

Slipstream is a fast bridge: the AI does the thinking, and Slipstream gives it everything on screen as quickly as possible, then does exactly what it says (after the safety rules).

<details>
<summary><b>Why it is fast</b></summary>

- Speech is transcribed on the Mac while you talk.
- Files are handled directly, not by clicking through Finder: "make a folder called trip on my desktop and open it in VS Code". It can make, find and open files inside your home folder, asks before opening anything that would run, and never deletes.
- Everyday requests never reach a model: "scroll down", "close Brave", "next tab", "go to github.com", "click Save", "open Safari and search for flights".
- It works while you talk: in "close Brave and open YouTube...", Brave closes before you finish the sentence.
- Keep talking while it works to add or correct something. Say "stop" to stop.
- Other requests first go to a fast lane: a small text-only call to Haiku that reads controls and text instead of a picture, for up to six steps. It takes about 0.4 s and starts during your last words. Only harder requests need a screenshot, and in a camera, video or canvas window that look starts at the same time.
- Each action runs as soon as the AI finishes writing it, before the rest of the reply arrives.
- The newest screen frame is always in memory, and macOS says when the screen stops changing, so there are no fixed waits.
- Controls are read from the accessibility tree, which gives exact positions.
- Safety checks are local rules, not another model call.
- Before saying it is done, it checks on the Mac that the last step visibly worked, and tries again if not.

</details>

---

## What leaves your Mac

- **Your voice never does.** It is turned into text on the Mac.
- **To the AI provider you pick, with your own key**: what you said as text, the app and window in front, the names of its controls and its text, the titles of other open windows and, for harder requests, a screenshot of that display. Turn page text off, or list private apps and sites, in Settings.
- **To GitHub**: only when you check for updates.
- **Nothing else.** No account, no analytics, no server of ours. Keys are kept in your Keychain. History is off unless you turn it on, and stays on the Mac.

<p align="center">
<img src="docs/images/notice-dark.png" alt="The notice shown before anything is sent" width="420">
</p>

---

## Safety

Slipstream asks before it presses things like Send, Delete, Buy or Publish, before Return in chat apps and terminals, and before quitting an app. It refuses to type in password fields. These rules match English words on labelled controls. An unlabelled button or another language can get past them, so watch it work.

Most AI requests send the provider you picked the titles of your open windows, plus the names of controls and the text in the window in front; harder ones also send a screenshot of that display, sometimes before you finish speaking when the window is a camera, video or canvas. You can turn page text off, and list private apps and sites whose contents are never read. A screenshot shows the whole display, so a private window beside the one you are using can still appear in it. Whatever is visible is included, so hide secrets first. Speech stays on the Mac. Timings are kept in a local file that never contains what was said or seen.

---

## Using it

The bar under the drop lists anything still missing, with a button to fix each one. Pick which AI answers in Settings (Claude, OpenAI, Google Gemini, Groq, OpenRouter, DeepSeek, Ollama or LM Studio on this Mac, or your own address) and paste its key; each key is stored in your Keychain and sent only to that provider. The Test button checks the choice with one tiny request.

- Hold **right Alt** (right Option on a Mac keyboard) or **right Ctrl**, talk, let go. Or click the drop at the top of the screen and talk; it stops by itself when you go quiet. The keyboard icon lets you type.
- **Double-tap right Alt** to keep it listening; tap once more or say "stop listening" to end it. It is told that not everything it hears is for it. While this is on, the words of everyone it hears are sent to the AI as text.
- Control-Option-Space also works. In Settings you can pick another talk key (right Option, right Command, right Control, Fn, or a combination you record) and change or turn off the backup shortcut. The bar names the key you chose.
- Click anywhere, press any key, scroll, or press Stop to take over. "Relaxed" in Settings asks for bigger movements first, for shaky hands or a drifting pointer.
- **History...** in the menu bar lists past requests with the answer, how long it took and whether it worked. Search, copy an answer, run it again or delete. It is kept only while "Keep a history" is on in Settings, never keeps passwords or keys, and holds the last 200.
- **Notes for each app** (Settings): short notes such as "In Mail, sign emails with Best, Sam". The AI sees an app’s notes only while that app is in front.
- **ChatGPT plan instead of a key**: pick "ChatGPT plan (no key)" in Settings. It uses the Codex tool you signed in to yourself (`codex login`), with Codex's own tools switched off. It costs nothing extra but takes about 3 seconds a step, against under 1 for Haiku.
- **Show Me Only** in the menu bar: it explains and points, and you do every click. Clicking, typing, opening and files are refused in code, whatever the AI writes.
- "Copy that chart as a picture" puts that part of the screen on the clipboard, ready to paste.
- **Check for Updates...** in the menu bar asks GitHub for a newer version. It is installed only if it carries this project's signature, only after you say yes, and the old version is kept in case the new one does not stay open. A daily look can be turned on in Settings; it is off at first.
- The first time, a notice says what is sent to the AI provider (words, screen text, pictures) and that your voice stays on the Mac. Nothing is sent until you accept.
- The menu bar icon shows idle, listening or working. A second copy of the app is not started; the first one comes to the front.

<p align="center">
<img src="docs/images/history-dark.png" alt="History window" width="560">
</p>

<details>
<summary><b>Teach mode</b></summary>

Say "show me how to export this as a PDF". It draws a numbered box on the next thing to click, waits while you do it, then shows the next step. Say "make the drawings green" or "clear the drawings". Escape ends it.

</details>

<details>
<summary><b>Watching, scoring and drawing</b></summary>

- "Tell me when the download finishes." "Press Skip whenever it appears." These run on your Mac and cost nothing.
- "Keep score of this game." Anything that needs judgment sends a picture to the AI when the screen changes, about once a second and up to three times a second while something is happening, for up to 600 looks. Ask for "a picture every time someone wins" and the very frame it judged is saved to Pictures/Slipstream. A quick glance spots the moment, then one careful look decides what to do, so an event that stays on screen is counted once. It watches only the app where you started, pauses when you switch away, and ends after two minutes away, or when you say stop or press Escape.
- "Write my name above my head, I am Sam, on the left." Labels and pictures put on something stay with it as it moves. Following happens on the Mac.
- Tell it who is who by place or clothes: "I am on the left in blue, my friend is on the right". With always listening on, new words such as a countdown make it look at once.
- It can draw over the screen, only when you ask: whole pictures it makes up ("draw a cat"), lines, arrows, circles, boxes, freehand strokes, text and emoji.
- "Write hello in big red letters." "Put a shopping list on screen: milk, eggs." "Get rid of that."

</details>

<details>
<summary><b>Notes for each app</b></summary>

<p align="center">
<img src="docs/images/notes-dark.png" alt="Notes for each app" width="420">
</p>

</details>

---

## Speed test

Click a square that jumps around a 16x16 grid for 60 seconds (`scripts/reflex_bench.py`, M3 Pro, one run each, December 15, 2026):

| | Clicks | Average reaction |
|---|---|---|
| Slipstream, AI looks once and the Mac follows the color | 1,735 | 28 ms |
| Slipstream, Claude Haiku looks before every click | 45 | 1,328 ms |

The first row is not AI reaction time. It works only for targets that keep one clear color. OpenAI shows 210 clicks and 276 ms for Skydive (322 and 178 ms on its fastest setting), where the model itself looks at every square, so only the second row compares like with like. This is our own version of that test, not the official one.

<details>
<summary><b>Commands for measuring and testing</b></summary>

| Command | What it does |
|---|---|
| `.build/release/Slipstream check` | Tests your key with text only |
| `.build/release/Slipstream bench [app]` | Times screen capture and element reading |
| `.build/release/Slipstream bench-speech file` | Times speech recognition on a recording |
| `.build/release/Slipstream bench-talk file` | Shows which parts of a recorded sentence would run mid-sentence |
| `.build/release/Slipstream run --dry-run "request"` | Shows the first group of actions without doing them |
| `.build/release/Slipstream gallery` | Shows every state of the on-screen design for five seconds |
| `.build/release/Slipstream stats` | Your own p50 and p95 timings |
| `scripts/test.sh` | Unit tests |
| `scripts/loop_test.py .build/release/Slipstream` | Full loop against a fake Claude |
| `scripts/reflex_bench.py .build/release/Slipstream` | The speed test above (takes over the mouse for a minute) |
| `scripts/fast_eval.py` | Times the fast lane and checks its plans (uses your key, under 1 cent) |
| `scripts/demo_eval.py` | Checks the first plan for sentences from public demos (uses your key, about 1 cent) |
| `scripts/provider_test.py` | The agent loop through the provider adapter, against a fake chat-completions server |
| `scripts/speed_eval.py` | Tests request settings for speed on Haiku (uses your key, about 2 cents) |
| `scripts/check_test.py .build/release/Slipstream` | Tests the self-check on a hidden window, without taking over your screen |
| `scripts/codex_test.py .build/release/Slipstream` | The ChatGPT plan path against a stand-in for Codex |
| `scripts/showonly_test.py .build/release/Slipstream` | Show-only mode against a fake Claude that tries to act |
| `scripts/update_test.py .build/release/Slipstream` | The whole update on copies in a temporary folder |
| `scripts/freefall03_test.py .build/release/Slipstream` | An empty reply is an error, and a run whose every step is refused stops after three turns |
| `scripts/screen_test.py .build/release/Slipstream` | 30 everyday tasks and two games (TypeRacer, skribbl.io) on the real main display, checked by what the Mac shows (takes over the screen, a few cents) |
| `scripts/release.sh` | Makes and signs the files of a release (needs the private update key) |
| `scripts/click_eval.py` | Times Haiku and checks its clicks (uses your key; `--all` adds the costlier models) |

`.build/debug/Slipstream shots <folder>` draws the app's windows into PNG files, light and dark, without opening any window. The pictures in this README come from it.

</details>

---

## FAQ

**Do I need an API key?** Not with Ollama or LM Studio running a model on your Mac, or with your ChatGPT plan through Codex. For the best speed, a Claude key with Haiku is the quickest and one of the cheapest.

**Where does my key go?** Into your login Keychain, and only to the provider it belongs to. It is never written to a file or a log.

**Will it take over my mouse?** While it works, yes. Move the mouse, press a key, scroll, press Escape or say "stop", and it stops at once. "Work in the background" in Settings lets it act in your apps while you keep using the pointer.

**Does it listen all the time?** Only while you hold the talk key, or after you double-tap it to keep listening. The sound is turned into text on the Mac and never leaves it.

**Intel Mac?** Not supported. Slipstream is built for Apple silicon and macOS 26.

**Do I need Xcode?** No. The Command Line Tools build and test everything.

**It says a permission is missing, but I gave it.** After an update, macOS sometimes needs it again. Remove Slipstream from that list in System Settings > Privacy & Security, add it back, and restart Slipstream.

---

## Contributing

Bug reports with the exact words you said help most. See [CONTRIBUTING.md](CONTRIBUTING.md). Security problems: [SECURITY.md](SECURITY.md).

---

## License

[MIT](LICENSE). Free to use, change and share.
