# Developing CPR Helper

How to set up your computer, run the app in the Garmin simulator, put it on
your watch, and change the code safely. The README covers what the app does.
This file covers how to work on it.

---

## 1. One-time setup

### 1.1 Install the tools

| Tool | Where | Notes |
|---|---|---|
| **Connect IQ SDK Manager** | <https://developer.garmin.com/connect-iq/sdk/> | Downloads the SDK and the device files. You need a (free) Garmin account to download device files. |
| **VS Code** | <https://code.visualstudio.com/> | |
| **Monkey C extension** | VS Code → Extensions → search "Monkey C" (by Garmin) | Gives you build, run and debug commands. |
| **Java 17+** | <https://adoptium.net/> | The compiler is a Java program. Many systems already have it (`java -version`). |
| **Python 3** (optional) | <https://www.python.org/> | Only for the detector tests in `tools/`. |

### 1.2 Download the SDK and your watch

1. Open **SDK Manager** and sign in with your Garmin account.
2. **SDK tab:** download the latest SDK and click **Use this SDK**.
3. **Devices tab:** download **fēnix 7 Pro Solar** (`fenix7pronowifi`).
   Also download any other watch you want to try in the simulator.

If you're not sure which Fenix 7 Pro you have, look on the watch under
*Settings → System → About*. The **Sapphire Solar** (Wi-Fi) model is
`fenix7pro`. The plain **Solar** model is `fenix7pronowifi`.

### 1.3 Create a developer key (once per computer)

In VS Code, press `Ctrl/Cmd+Shift+P` and run **Monkey C: Generate a Developer
Key**. Save it somewhere outside this repo, for example
`~/garmin/developer_key.der`. Every build is signed with this key.

> Keep the key. Store uploads of the same app must be signed with the same
> key. `.gitignore` already blocks `*.der` / `*.pem` so it can't be committed
> by accident.

### 1.4 Verify the setup

```bash
monkeyc --version
```

If the command isn't found, the SDK's `bin` folder isn't on your PATH. VS Code
works without it. It only matters for the command line (§4).

---

## 2. Get the code

```bash
git clone https://github.com/roniroo/cpr-wrist-watch.git
```

```bash
cd cpr-wrist-watch
```

```bash
code .
```

---

## 3. Run it in the simulator

1. In VS Code, open any file in `source/`.
2. Press **F5**, or run **Monkey C: Run** from the command palette.
3. Pick **fenix7pronowifi** when it asks for a device.

The simulator opens with a Fenix 7 Pro on screen. Click the watch's buttons or
use these keys:

| Watch button | Simulator |
|---|---|
| START (top right) | click it, or `Enter` |
| BACK (bottom right) | click it, or `Esc` |
| UP / DOWN (left) | click them, or arrow keys |
| MENU (hold UP) | **Settings → Trigger Menu** in the simulator, or right-click and hold UP |

### What to test in the simulator

- **Start screen:** UP/DOWN changes the metronome rate, and it stays changed
  after a restart.
- **Metronome:** the beat dot pulses at the set rate. The simulator can play
  tones if you enable sound in its menu.
- **Stopwatch and 2-minute alert:** waiting 2 minutes is slow. Use **Settings →
  Time Simulation** (or **Simulation → Time Simulation**, depending on the SDK
  version) to speed up time. The red "2 MINUTES" screen should appear, and the
  ring should start again.
- **Hands-off:** with no motion the coaching line says *START PUSHING*. Rate
  and depth show `--`.
- **Input lock:** during CPR, BACK should only show "Press START to stop".
  Clicking the screen and swiping should do nothing.
- **Report:** press START. Check the pages with UP/DOWN, and BACK returns to
  the start screen. **MENU → Last report** should show it again.
- **Settings:** the menu toggles, the rate picker and units. Also try **File →
  Edit Persistent Storage → Edit Application.Properties data** to mimic changing
  settings from the phone.

### What the simulator *can't* test

**Rate and depth.** The simulator has no real wrist motion, so those come from
the real watch, ideally on a CPR manikin (§5).

### Debugging

- `System.println("...")` output shows in the VS Code **Debug Console**.
- To set a breakpoint, click in the left margin, then run **Run → Start
  Debugging**.
- To see memory use, open **File → View Memory** in the simulator.

---

## 4. Build from the command line (optional)

```bash
monkeyc -f monkey.jungle -d fenix7pronowifi -o bin/CprHelper.prg -y ~/garmin/developer_key.der -w
```

Run it in the simulator from the command line:

```bash
connectiq
```

```bash
monkeydo bin/CprHelper.prg fenix7pronowifi
```

(`connectiq` starts the simulator. Leave it open, then run `monkeydo` in a
second terminal.)

---

## 5. Put it on your watch

1. VS Code: run **Monkey C: Build for Device** and pick `fenix7pronowifi`.
   Choose an output folder. You get `CprHelper.prg`.
2. Plug the watch into your computer with its USB cable.
   - **Windows:** it shows up as a drive in File Explorer.
   - **Mac:** Garmin watches use MTP, which Finder can't open. Install
     [OpenMTP](https://openmtp.ganeshrvel.com/) or Android File Transfer.
3. Copy `CprHelper.prg` into **`GARMIN/APPS/`** on the watch.
4. Unplug the watch. **CPR Helper** appears in the app list. On a Fenix, press
   START from the watch face and scroll to it.

To update, copy the new `.prg` over the old one. To remove the app, delete the
file, or remove it in Garmin Connect.

### Seeing log output from the real watch

1. On the watch drive, create the empty file **`GARMIN/APPS/LOGS/CPRHELPER.TXT`**.
   Its name must match the `.prg` name, in upper case.
2. Use the app.
3. Plug the watch back in. `System.println` output is now in that file.

If the app crashes, look in **`GARMIN/APPS/LOGS/CIQ_LOG.YML`** for the error and
line number.

### Testing rate and depth for real

- **Where:** practise on a CPR training manikin with a depth gauge or click
  indicator. Don't practise on a person.
- **Wear it right:** wear the watch on the wrist of the hand **on top**, snug,
  and keep your arms straight.
- **Check the depth reading:** compare the watch's depth number with the
  manikin's gauge. If the watch is steadily off, set **Depth calibration %**:
  *Garmin Connect app → Device → Activities & Apps → CPR Helper → Settings*.
  For example, set 110 if it reads 10% low.
- **Check the rate:** compare the rate with a metronome app on your phone.

---

## 6. Tests and checks

### Detector simulation (no Garmin tools needed)

```bash
python3 tools/detector_sim.py
```

`tools/detector_sim.py` is a line-for-line Python copy of
`source/CompressionDetector.mc`. It produces simulated wrist accelerometer
data, with different rates, depths, pauses, wrist tilt, noise and a still
wrist, runs the detector on it, and checks the count, rate and depth.

> **Rule:** if you change the detector in Monkey C, make the same change in
> `detector_sim.py` and rerun it. CI runs this on every push.

### Compile check (no Garmin login needed)

```bash
tools/compile_check.sh /path/to/connectiq-sdk
```

This compiles the app with strict type checking (`-l 3`). It uses a minimal
stand-in device file in `tools/stub-device/` for when the real Fenix device
files aren't installed. The stand-in works for compiling but not for the
simulator. CI also runs this on every push (`.github/workflows/compile.yml`).

On a Mac the SDK lives at roughly
`~/Library/Application Support/Garmin/ConnectIQ/Sdks/connectiq-sdk-mac-<version>/`.

---

## 7. Code map

```
manifest.xml              app id, supported watches, Sensor permission, min API 3.1
monkey.jungle             build config
source/
  CprApp.mc               entry point; loads settings
  StartView.mc            ready screen. UP/DOWN = rate, START = begin, MENU = settings
  CprView.mc              live CPR screen + CprDelegate (only START works during CPR)
  CprSession.mc           metronome timer, stopwatch, 2-min alerts, stats, builds report
  CompressionDetector.mc  accelerometer samples -> compressions, rate, depth
  ReportView.mc           paged report (also used for "Last report")
  SettingsMenu.mc         on-watch settings menu + rate picker
  Settings.mc             settings stored as app Properties (shared with phone app)
  Fmt.mc                  time/percent formatting, text drawing helper
resources/
  strings/strings.xml     app name + phone-settings labels
  settings/               properties.xml (defaults) + settings.xml (phone-app UI)
  drawables/              launcher icon
tools/
  detector_sim.py         Python copy of the detector + simulated CPR tests
  compile_check.sh        SDK compile without Garmin device files
  stub-device/            minimal fenix7pronowifi definition for compile_check
```

### How a CPR session flows

```
StartView --START--> CprSession.start()
                       |- Timer every half-beat -> onTick(): beep/vibrate, 2-min check, redraw
                       '- Sensor listener (1 s batches) -> CompressionDetector -> onCompression(): stats
CprView draws CprSession's live state every tick
START --> CprSession.stop() -> report Dictionary -> saved to Storage("lastReport") -> ReportView
```

### Things to know before changing code

- **Guideline targets** are constants at the top of `CprSession.mc`:
  `RATE_LOW/HIGH` (100–120) and `DEPTH_LOW/HIGH` (5–6 cm).
- **Metronome range** (80–140, default 120) is in `Settings.mc` *and*
  `resources/settings/settings.xml`. Change both.
- **The input lock is on purpose.** `CprDelegate` swallows every touch and key
  except START, so a wrist on a chest can't stop CPR. Keep it that way.
- **Screen layout** uses fractions of the screen height, so it adapts to other
  watches. Check round *and* rectangular screens (e.g. Venu Sq) in the
  simulator if you add devices.
- **Adding a watch:** run **Monkey C: Edit Products** (or edit `manifest.xml`),
  then download that device in SDK Manager.
- **Accelerometer** rate is the device max, capped at 50 Hz. Data arrives in
  1-second batches (`:period => 1`).

---

## 8. Publishing to the Connect IQ Store (later)

1. Run **Monkey C: Export Project** to make a `.iq` file containing all
   supported watches.
2. Upload it at <https://apps.garmin.com/developer/>. Sign it with the same
   developer key every time.
3. Garmin reviews medical-sounding apps carefully, so keep the disclaimer in
   the description.

---

## 9. Troubleshooting

| Problem | Fix |
|---|---|
| `Invalid device id specified` | That watch's device files aren't downloaded. Open SDK Manager → Devices and download it. |
| `Invalid device id found in the application manifest` (warning) | Harmless. You don't have every listed watch downloaded. |
| Simulator won't open on Linux | Recent Ubuntu versions lack `libwebkit2gtk-4.0`, which the simulator needs. Use Windows/macOS or Ubuntu 22.04. |
| App not in the watch's app list after copying | Make sure the file is in `GARMIN/APPS/` (not a subfolder) and that it was built for your exact model (`fenix7pronowifi` vs `fenix7pro`). |
| App shows "IQ!" icon / crashes on watch | Read `GARMIN/APPS/LOGS/CIQ_LOG.YML` for the error and line number. |
| No beep on the watch | Turn on system tones: *Settings → System → Sound & Vibration → Tones*. Also check that **Beep** is on in the app's settings. |
| Rate/depth stay `--` on the watch | Compressions are below the detection threshold, or the watch is loose. Push firmly with straight arms and the watch on your top hand. |
