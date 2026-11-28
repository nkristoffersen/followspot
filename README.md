# Followspot

An open-source macOS companion app for the **Logitech Spotlight 2** presenter, inspired by
[Projecteur](https://github.com/jahnf/Projecteur) (Linux). No Logi Options+ required.

Hold the presenter's top button to show the current pointer mode, which follows the presenter's motion:

- **Spotlight**: dims the screen around a circle / rounded / square cut-out
- **Red / Green Laser**: a glowing dot with a fading comet tail
- **Magnifier**: a round zoom lens (needs Screen Recording permission)

Release it and the overlay fades out. **Double-tap** the touch surface to keep the overlay on
(hold to move it), and double-tap again to turn it off. Using the remote hides the system cursor, and it stays hidden (even after the overlay fades) until you move the trackpad or a mouse.
Pick the mode, size and zoom right from the menu bar (⌘1–⌘4 while the menu is open).
Next/Back keep their native behaviour. The overlay stays visible to screen sharing (Zoom, Meet, Teams).

## Status

| Feature | State |
|---|---|
| Detect Spotlight 2 via Logi Bolt receiver (HID++ 2.0) | ✅ |
| Spotlight overlay (circle / rounded / square, shade, optional border, center dot), multi-display | ✅ |
| Red / green laser with tail, magnifier lens, menu-bar mode picker + size/zoom sliders | ✅ |
| Hide system cursor while showing (uses private `SetsCursorInBackground` CGS property) | ✅ |
| Top button → spotlight + pointer motion (diverted with raw XY) | ✅ |
| Double-tap to toggle (sticky overlay); a lone tap is replayed as a click | ✅ |
| Presentation timer: menu bar + on-screen clock, warning/overtime colours, hidden from screen sharing | ✅ |
| Battery level in menu | ✅ |
| Re-divert after the presenter sleeps / reconnects | ✅ (needs more real-world testing) |
| Direct Bluetooth connection (no receiver) | 🚧 matching is in place, untested |
| Vibration timer | 🚧 Spotlight 2 has no `0x1A00 PresenterControl`; probably feature `0x19B0` |
| Button remapping, long-press actions (e.g. cycle modes from the presenter) | ⏳ |

## Download

Grab `Followspot.zip` from the [latest release](https://github.com/nkristoffersen/followspot/releases/latest)
(universal: Apple silicon + Intel, macOS 14+). Unzip it and move `Followspot.app` to Applications.

Release builds are **not notarized** yet (it's set up and switches on once the Developer ID secrets
are added, see [docs/RELEASING.md](docs/RELEASING.md)), so Gatekeeper blocks the first launch. Open it once, then
go to System Settings → Privacy & Security → **Open Anyway**, or run:

```bash
xattr -dr com.apple.quarantine /Applications/Followspot.app
```

## Build & run

```bash
swift format lint --recursive --strict Sources Tests Package.swift scripts/rasterize-svg.swift
swift test
./scripts/bundle.sh
open build/Followspot.app
```

CI runs the same three steps (lint, test, build) on every push and pull request; tagging `v*`
publishes the built app as a GitHub release (see [docs/RELEASING.md](docs/RELEASING.md)). Style lives in `.swift-format`; fix lint findings
with `swift format --in-place --recursive Sources Tests Package.swift scripts/rasterize-svg.swift`.

macOS may ask for **Input Monitoring** (to talk to the receiver). Granting **Accessibility** (menu item)
makes pointer motion post real mouse-move events so apps show hover states. The magnifier needs
**Screen Recording**. `bundle.sh` signs with your "Apple Development" identity when one is in the
keychain so these grants survive rebuilds; ad-hoc signed builds (like the CI ones) lose them when
the app is replaced.

## Diagnostics

`hidpp-probe` lists every Logitech HID++ device, its features, battery and reprogrammable controls:

```bash
swift run hidpp-probe --wait            # wait for the presenter to wake up
swift run hidpp-probe --wait --listen   # divert controls for 30s and print button / motion events
swift run hidpp-probe --debug           # raw reports
```

Known Spotlight 2 (Bolt WPID `0xB506`) controls: a quick tap on the touch surface is CID `0x0050`
(a left click); press-and-hold switches to CID `0x00D8` (supports raw XY). Swipes and the side
(laser) button are not reported over HID++. `--divert-all` launches the app with every control
diverted and logged to stderr, for mapping.

## License

MIT, see [LICENSE](LICENSE).
