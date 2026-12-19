# Contributing

Thanks for helping. Bug reports with the exact words you said and what was on screen are the most useful thing you can send.

## Build and test

```bash
./scripts/app.sh && open build/Slipstream.app   # the app
scripts/test.sh                                  # unit tests, a few seconds
swift build && python3 scripts/loop_test.py .build/debug/Slipstream   # end to end against a fake AI server
```

Logic that can be tested without a screen lives in `Sources/SlipstreamCore`. Code that touches macOS (screen, accessibility, microphone) lives in `Sources/Slipstream`.

## Rules for changes

- **Nothing for one site, app or game.** Slipstream is a fast bridge between the AI and the Mac. If something fails on one site, find the general reason (missing context, a slow check, a wrong wait) and fix that.
- **Safety rules stay local and stay on by default.** Anything that sends, deletes, buys or runs asks first. Add a test for every new rule.
- **Nothing new leaves the Mac** without saying so in the README's "What leaves your Mac".
- **Faster or equal.** Changes on the path from speech to action should not add waiting.
- Keep pull requests small, with a test, and run `scripts/test.sh` first.

By sending a pull request you agree it is released under the MIT license.
