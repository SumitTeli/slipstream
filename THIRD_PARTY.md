# Third-party code

Parts of `Sources/SlipstreamCore/Risk.swift`, `Guard.swift`, `Instant.swift` and `Providers.swift` (the provider list and base URLs, the per-vendor thinking switches, the base-URL safety rules and the event-stream edge cases), and the test data in `Tests/SlipstreamCoreTests/FreefallTests.swift` and `ProviderTests.swift`, are adapted from Freefall.

Also adapted from Freefall (logic, edge cases and test data, rewritten in this app's own terms): `Journal.swift` and `HistoryView.swift` (the History window: search, day groups, what shows when a search hides the selection, old files still loading), `TalkKey.swift` and `ShortcutRecorder.swift` (the shortcut recorder, the list of keys macOS holds, the input-source check), `AppNotes.swift` and `AppNotesView.swift` (per-app notes, their caps and the prompt-marker cleaning), `Disclosure.swift` and `NoticeView.swift` (the first-run notice), `Takeover.swift` (pointer tolerance), and their tests (`JournalTests`, `TalkKeyTests`, `AppNotesTests`, `DisclosureTests`, `TakeoverTests`).

From Freefall 0.3.0: the lock, log-out and Force Quit chord list (`Keys.swift`), the local-model timeout (`Providers.swift`), browser-only shortcuts and their phrases (`Instant.swift`, `Quick.swift`), the stop after three refused turns, the empty-reply rule, the scroll check and the still-display snapshot (`Agent.swift`, `Screen.swift`), password-field masking (`Mask.swift`), the signed-link scrubbing (`Risk.swift`), the remote-script, sudo and disk-wipe patterns with their shell-escape readings (`Remote.swift`, and the 254 cases in `Fixtures/remote_cases.json`, made by running Freefall's own gate.py on strings from its tests), and the test data in `Freefall03Tests.swift` and `scripts/freefall03_test.py`.

Also: `ShowOnly.swift` (a teaching mode refused in code), `ChatGPTPlan.swift` and `Codex.swift` (finding, trusting and locking down Codex), `Update.swift`, `UpdateInstall.swift` and `Updater.swift` (the order of the update checks, whom to trust, the swap and the way back), the stop words in `Talk.swift`, and their tests (`ShowOnlyTests`, `ChatGPTPlanTests`, `UpdateTests`, `ParityATests`, `ParityBTests`, `scripts/codex_stub.py`, `scripts/codex_test.py`, `scripts/update_test.py`).

MIT License

Copyright (c) 2026 Freefall contributors

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.

From Freefall's gate parity fixture (`clients/brain/gate/tests/fixtures/gate_cases.json`): the 991 typed-text probes and their macOS verdicts in `Tests/SlipstreamCoreTests/Fixtures/freefall_gate_probes.json`, and the instant-command cases in `FreefallPortInstantTests.swift`, ported from `tests/test_instant.py`.
The silent-microphone watch (`MicWatch.swift`) follows Freefall's MicrophoneAudioWatch and its tests.
