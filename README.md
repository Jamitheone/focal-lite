# Focal Lite

A break timer for the Mac that you cannot ignore.

Focal Lite sits in the menu bar and times your work block. When the block is over and you keep working, your screen starts to blur, a little more every couple of minutes, until you step away. A real break clears it. No account, no network, no dependencies. It is one small Swift program you build yourself in a few seconds.

## Quickstart

```bash
git clone https://github.com/Jamitheone/focal-lite && cd focal-lite
./build.sh
./build/focal-lite
```

Needs macOS 13 or later (Intel or Apple silicon) and the Swift compiler (`xcode-select --install` if you do not have it). A focus ring appears in the menu bar with the minutes left in your block. Quit from that menu at any time.

## In a browser, or on your phone

`web/` is the same timer as an installable web app (PWA). Serve the folder over https (or `python3 -m http.server` and open localhost), then use Add to Home Screen on iPhone or Android, or Install in any desktop browser. It works offline after the first load, keeps its data on your device, and blurs only its own tab. Tests: `node web/test.js`.

## Free, and what the full version adds

Focal Lite is free and open source, and it is the whole break timer: the blur, the pause, the override, every setting below. Nothing in it is locked or timed.

The full version of Focal adds block and break lengths that adapt to your day, so hour one and hour six are not treated the same. It is 29 dollars, one time, at [thestaleysocial.com/focal-lite](https://thestaleysocial.com/focal-lite). Buying it is also the simplest way to support this project.

## How it works

- **Blocks.** Time only counts while you are at the keyboard or mouse. Short pauses (under 2 minutes) still count as working, so reading does not reset anything.
- **Blur.** Past the end of a block, the blur builds in 5 stages, one stage per 2 minutes of overtime by default. From stage 3 a plain message tells you how far over you are.
- **Breaks.** Stay away for the full break length and the blur clears and a new block starts. Stepping away for a couple of minutes eases the blur back down. A closed lid or a long stall counts as time away, and your blur and override count survive a restart.
- **Calls are never blurred.** If the microphone is in use, or Zoom, Teams, FaceTime or Google Meet is in front, Focal Lite pauses.
- **Override, with a cost.** "Override with a reason" gives you 15 more minutes if you type a real reason (15 characters or more). There is a short cooldown and a daily cap (2 by default), and every override is logged on your Mac so you can see your own pattern.
- **Start my break now** from the menu jumps straight to the break screen with a countdown.
- **Pause 1 hour** from the menu for anything else.

Focal Lite is a strong nudge, not a lockout. The overlay never blocks clicks or keys, and Quit always works.

## Settings

Menu bar icon, then Settings: block length, break length, minutes per blur stage, overrides per day, a soft chime when a break is due, start at login, and the color, size and position of the break message.

Config and the override log live in `~/Library/Application Support/Focal Lite/`. Start at login is a plain per-user LaunchAgent file that Focal Lite writes or removes when you save Settings.

## What it tracks

Everything stays on your Mac. Nothing is sent anywhere. There is no network code in the app.

- Whether there was keyboard or mouse input in the last few seconds, to time your block. No keystrokes or content are read.
- Whether the microphone is in use and which call app is in front, so calls are never blurred.
- Your block and break times, and any override you type (reason and time), in the local folder above.

It does not use the camera, read your screen, read your files or contact a server.

## Tests

```bash
python3 test_focal_lite.py
```

Builds the app, runs the logic self-test (`./build/focal-lite --selftest`), then launches headless against a scratch config. It never shows the overlay and never touches your real config.

## Layout

```
Sources/Core.swift       timing, blur stages, overrides, config. Pure logic, no UI.
Sources/App/main.swift   menu bar app, overlay, settings panel, self-test
Sources/Icon.swift       the menu bar glyph
build.sh                 universal swiftc build
test_focal_lite.py       build + self-test + headless launch
```

## Contributing

Help is welcome. See [CONTRIBUTING.md](CONTRIBUTING.md) for how to build, test and send a change, and for a list of things we would like help with.

## License

MIT. See `LICENSE`.
