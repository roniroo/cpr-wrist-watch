# CPR Helper for Garmin watches

A Connect IQ watch app for CPR. It gives you a metronome, measures your
compression rate and depth from the watch's accelerometer, runs a stopwatch
with an alert every two minutes, and shows a report when you stop.

> **Disclaimer.** This is a support tool for people trained in CPR. It does not
> replace training. The depth reading comes from a wrist accelerometer and is
> an **estimate**. **Call emergency services first (911 / 112 / 999).** The app
> has not been validated or certified as a medical device. Use it at your own
> risk.

Inspired by [LukasQ/garmin-cpr](https://github.com/LukasQ/garmin-cpr) and
[jettdlee/GarminCPRApp](https://github.com/jettdlee/GarminCPRApp). The code
here is new.

## Features

| | |
|---|---|
| **Metronome** | Beep and short vibration on every beat. The default is **120/min**. You can set 80–140/min with UP/DOWN on the start screen, in the Settings menu, or from the Garmin Connect app. |
| **Measured rate** | Counts each compression from the accelerometer and shows your live rate. Green means 100–120/min. Orange means *FASTER* or *SLOWER*. |
| **Estimated depth** | Integrates the motion of each compression to estimate depth in cm or inches. Green means 5–6 cm (2–2.4 in). Orange means *PUSH HARDER* or *EASE UP*. |
| **Stopwatch** | Starts when you press START to begin CPR. An outer ring fills over each 2-minute cycle. |
| **2-minute alerts** | Every 2:00: three long vibrations, an alarm tone, and a red "2 MINUTES – Switch compressor / Check rhythm" screen for 6 s. These alerts ignore the beep and vibrate toggles. |
| **Hands-off timer** | When compressions stop, the coaching line shows *HANDS OFF 4s*. At 10 s or more it turns red: *RESUME CPR*. |
| **Report** | Press START again to stop. The report shows start time, duration, compression count, 2-minute alerts, average rate and % in target, average depth and % in target / too shallow / too deep, compression fraction (hands-on %), hands-off time, and rate and depth for each 2-minute cycle. The last report is saved, and you can reopen it from *Settings → Last report*. |
| **Pocket-proof** | During CPR, taps, swipes, BACK and the other buttons are ignored, so your wrist on a chest can't stop or close the app. Only the physical START button stops it. |

## Using it

1. Open **CPR Helper**. Set the metronome with **UP/DOWN** if needed (default 120).
2. Press **START** and begin compressions. The stopwatch starts.
3. Wear the watch on the wrist of the hand **on top** and keep your arms straight.
4. Follow the beat. Watch the rate and depth numbers and the coaching line.
5. Press **START** to stop. Scroll the report with **UP/DOWN**. **BACK** closes it.

**MENU** (hold UP on most watches) opens the settings: metronome rate, beep
on/off, vibrate on/off, depth units, and the last report.

### Settings in the Garmin Connect app

Under *Garmin Connect → Device → Activities & Apps → CPR Helper → Settings*:
metronome rate, beep, vibration, depth units, and **depth calibration %**. If
you practise on a manikin with a depth gauge and the watch reads 10% low, set
calibration to 110.

## How the measurement works

The detector is in `source/CompressionDetector.mc`:

1. It reads the accelerometer at 25–50 Hz and works with `|accel| − 1 g`, so
   how the watch is tilted doesn't matter.
2. A 0.4–4 Hz band-pass filter leaves one clean peak per compression.
3. A peak detector with an adaptive threshold, hysteresis and a 250 ms lockout
   counts compressions. It uses sub-sample timing.
4. **Rate** is 60 000 ÷ the median of the last 5 peak-to-peak intervals.
5. **Depth** comes from integrating each compression cycle twice, removing the
   mean and drift. This works because a chest compression ends where it
   started.

`tools/detector_sim.py` is a Python copy of the same algorithm. It runs against
simulated CPR traces: different rates and depths, pauses for breaths, a tilted
wrist, sensor noise and bias, and a still wrist. CI runs it on every push:

```bash
python3 tools/detector_sim.py
```

**Limitations.** The wrist is not the sternum. Bent elbows, a soft mattress, or
a watch that moves on the wrist all affect the depth estimate. Data arrives in
1-second batches, so the numbers lag by about a second. Treat depth as a
guide, and calibrate it on a manikin if you can.

## Building and installing

> Full developer guide (simulator, sideloading, debugging, tests): **[DEV.md](DEV.md)**

You need the [Connect IQ SDK](https://developer.garmin.com/connect-iq/sdk/)
(the SDK Manager also downloads device files), VS Code with the **Monkey C**
extension, and a developer key (*Monkey C: Generate Developer Key*).

1. Open this folder in VS Code.
2. **Add your watch.** Run *Monkey C: Edit Products* and tick your model. Only
   a handful of common models are listed in `manifest.xml` to start with.
3. **Try it in the simulator.** Run *Monkey C: Run* or press F5. The simulator
   has no real accelerometer, so rate and depth show `--`. The metronome,
   stopwatch, alerts and report all work.
4. **Install on your watch.** Run *Monkey C: Build for Device*. Plug the watch
   in over USB and copy the `.prg` into `GARMIN/APPS/` on the watch. Unplug it,
   and the app appears in your apps list.

**Fenix 7 Pro Solar:** the app is set up for this watch. Garmin's device id
for the Wi-Fi-less fēnix 7 Pro Solar is `fenix7pronowifi`, and the Sapphire
Solar (Wi-Fi) model is `fenix7pro`. Both are in `manifest.xml`. In the SDK
Manager, download the device files for whichever one you have. If you're
not sure which it is, look under *Settings → System → About* on the watch.
On the Fenix, START is the top-right button, MENU is a long press on the
middle-left (UP) button, and BACK is bottom right.

Command-line build:

```bash
monkeyc -f monkey.jungle -d fenix7pronowifi -o bin/CprHelper.prg -y /path/to/developer_key.der
```

## Project layout

```
source/
  CprApp.mc               app entry point
  StartView.mc            ready screen (UP/DOWN = rate, START = begin, MENU = settings)
  CprView.mc              live CPR screen + input lock
  CprSession.mc           metronome, stopwatch, 2-min alerts, stats, report
  CompressionDetector.mc  accelerometer -> compressions, rate, depth
  ReportView.mc           paged end-of-CPR report
  SettingsMenu.mc         on-watch settings + rate picker
  Settings.mc             persisted settings (shared with the phone app)
  Fmt.mc                  formatting helpers
resources/                strings, icon, phone-app settings
tools/detector_sim.py     Python copy of the detector + simulator tests
```

## Ideas for later

- Save each CPR event as a FIT activity so it syncs to Garmin Connect.
- Optional 30:2 mode with a "give 2 breaths" prompt.
- A timer for epinephrine (adrenaline) doses every 3–5 minutes.

## License

MIT
