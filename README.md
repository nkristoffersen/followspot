# Limelight

An open-source macOS companion app for the **Logitech Spotlight 2** presenter, inspired by
[Projecteur](https://github.com/jahnf/Projecteur) (Linux). No Logi Options+ required.

Hold the presenter's top button to show the current pointer mode, which follows the presenter's motion:

- **Spotlight**: dims the screen around a circle / rounded / square cut-out
- **Red / Green Laser**: a glowing dot with a fading comet tail
- **Magnifier**: a round zoom lens (needs Screen Recording permission)

Release it and the overlay fades out. The system cursor is hidden while the overlay is shown.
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
| Battery level in menu | ✅ |
| Re-divert after the presenter sleeps / reconnects | ✅ (needs more real-world testing) |
| Direct Bluetooth connection (no receiver) | 🚧 matching is in place, untested |
| Vibration timer | 🚧 Spotlight 2 has no `0x1A00 PresenterControl`; probably feature `0x19B0` |
| Button remapping, long-press actions (e.g. cycle modes from the presenter) | ⏳ |

## Build & run

```bash
swift test
./scripts/bundle.sh
open build/Limelight.app
```

macOS may ask for **Input Monitoring** (to talk to the receiver). Granting **Accessibility** (menu item)
makes pointer motion post real mouse-move events so apps show hover states. The magnifier needs
**Screen Recording**. Builds are ad-hoc signed, so macOS may forget these grants after a rebuild.

## Diagnostics

`hidpp-probe` lists every Logitech HID++ device, its features, battery and reprogrammable controls:

```bash
swift run hidpp-probe --wait            # wait for the presenter to wake up
swift run hidpp-probe --wait --listen   # divert controls for 30s and print button / motion events
swift run hidpp-probe --debug           # raw reports
```

Known Spotlight 2 (Bolt WPID `0xB506`) controls: top button = CID `0x00D8` (supports raw XY).

## License

MIT
