# Contributing to Focal Lite

Thanks for wanting to help. Focal Lite is small on purpose, so it is easy to read all of it before you change it.

## Build and test

```bash
./build.sh
python3 test_focal_lite.py
```

The test builds the app, runs the logic self-test and does a headless launch against a scratch folder. It should print `focal-lite all ok`. Please run it before you open a pull request.

## Ground rules

- **Local only.** No network calls, no analytics, no accounts. This is the promise the README makes.
- **No dependencies.** Swift and the system frameworks only.
- **Logic goes in `Sources/Core.swift` with an assert in the self-test.** UI stays in `Sources/App/main.swift`.
- **Old configs must keep loading.** New settings are optional fields with a default.
- **It stays a nudge.** Nothing that blocks input, hides Quit or makes the app hard to stop.
- **Fixed lengths stay.** Lengths that change through the day are part of the paid full version, which is what funds this work. Everything else is fair game.
- **Small pull requests.** One change, described in plain words, with what you tested.

## Things we would like help with

- Pause while the screen is being shared or mirrored.
- Calendar awareness: do not blur during a meeting that is on the calendar.
- A proper `.app` bundle and a signed, notarized release build.
- Visual testing on more setups: several displays, full screen apps, different macOS versions.
- Translations of the break message and the menu.

## Reporting a bug

Open an issue with your macOS version, what you did, what you expected and what happened. If the blur is stuck, say which stage it was on and whether a call app was open.

## Sending a change

1. Fork the repo and make a branch.
2. Make the change and add or update a self-test assert if you touched logic.
3. Run `python3 test_focal_lite.py`.
4. Open a pull request.

By contributing you agree that your work is released under the MIT license in this repo.
