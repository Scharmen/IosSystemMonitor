# System & Power Monitor for the macOS Menu Bar

System & Power Monitor is a small Mac app that lives in your menu bar. It shows **CPU, GPU, RAM, disk, network and power consumption** at a glance and keeps a **history**, so you can see how these values change over time, including how much energy your Mac uses while it sleeps.

> The current version is on the [releases page](https://github.com/Scharmen/IosSystemMonitor/releases/latest). Feedback and bug reports are welcome in [Issues](https://github.com/Scharmen/IosSystemMonitor/issues). Answers to common questions are on the [support page](SUPPORT.md).


---

## Features

**In the menu bar**
- Live values, updated every 2 seconds: ⚙️ CPU · 🎮 GPU · 🧠 RAM · 💽 Disk · 🌐 Network · ⚡ Power (watts)
- You choose what's shown: switch the values on or off at the bottom of the panel
- RAM can be shown as **percentage**, **used**, **used / total** or **available**

**Click the menu bar item** to see all values in two columns with progress bars, a two-colored memory bar that shows how much of the used RAM belongs to the CPU (apps and system, blue) and how much to the GPU (turquoise), the menu bar settings, and the **Show History…** button.

**Disk space:** the panel shows how much space is available. The bar tells used space apart from **purgeable** space, which macOS frees by itself when it's needed and which therefore counts as available. Below that you see how the usage changed in the last 30 days (as far as the history goes back), a warning when less than 10% is available, and a link to the storage settings of macOS.

**CPU cores:** a small bar for each core shows how busy it is. Hover over a bar to see its value. Below them you see how many cores of each kind your Mac has; macOS doesn't tell apps which bar belongs to which kind.

**Memory in detail:** below the memory bar you see what the RAM is used for: apps, system and compressed memory (together the used memory), files cached in otherwise free memory, and swap, which is memory moved to the disk.

**Network:** current download and upload speed, a curve of the last three minutes, and how much data was transferred today. This covers Wi-Fi and Ethernet, including your local network. Traffic through a VPN counts once.

**Energy today:** what your Mac used since midnight, with the cost if you set an electricity price.

**Thermal state:** normal, elevated, high or critical. It tells you whether your Mac has to slow down because of heat. macOS doesn't offer apps the temperature itself or the fan speed.

**Uptime:** the panel shows how long your Mac has been running since it was last started, including sleep. Hover over it to see when that was.

**Top 5 programs:** the panel lists the five programs that use the most **CPU** or **GPU** right now. An app and its helper processes count as one program.

**Version:** the top right corner of the panel shows the installed version and, in brackets, the build. For downloaded builds that's the date and time they were made, e.g. `20261230.2145`.

**History window**
- One toolbar sets the time span for everything: **1 hour, 24 hours, 7 days, 30 days, 1 year or everything**, with arrows to step back and forward in time
- **Overview:** cards with the key values (CPU, GPU, memory, power, energy and cost, network, disk, time asleep, uptime) and charts for CPU, GPU, power, memory, network, thermal state and disk. The memory chart shows how much belongs to the CPU (apps and system, blue) and how much to the GPU (turquoise)
- **Drag across a chart to zoom in**, down to individual 30-second values; **Zoom Out** goes back one step. Swipe sideways with two fingers to move through time
- Hover over a chart to see the exact time and value right next to the mouse, on all charts at once
- The lighter band around each line shows the **lowest and highest value**, so short spikes stay visible even over long time spans
- **Hide gaps:** squeezes out the time your Mac was asleep or off, so the charts only show recorded time (the gaps stay visible as narrow bands)
- **Network:** the data received and sent per hour, day or month, and the speed over time with its peaks. Recording begins with version 1.1
- **Thermal state:** a chart on the overview shows when your Mac got warm and had to slow down. Recording begins with version 1.1
- **Energy:** a bar chart of the energy used per hour, day or month, split into awake and asleep, with totals and cost for the selected time span
- **Programs:** the five programs that used the most **CPU** and **GPU** in the selected time span, with their average share
- **Sleep:** a sortable table of every sleep with when, how long, how much energy it used (Wh) and the average power
- **Uptime:** a sortable table of every time your Mac was started, with how long it ran, plus the longest uptime. Recording begins with this version; earlier starts aren't known

**Small storage footprint**
- The last **7 days** are kept in full detail (one value every 30 seconds)
- After that, older data is automatically condensed into **15-minute** averages (up to 90 days), then **hourly** averages
- The top **programs** are kept per 5 minutes for 7 days, per hour up to 90 days, then per day
- **A whole year of history takes about 10 MB**, and every additional year a bit more than 1 MB
- You choose how long history is kept: 1 day, 1 week, 1 month, 3 months, 1 year, **a custom number of years (1–50)** or unlimited
- Recording pauses automatically if your disk has less than 1 GB free

**Private by design:** all data stays on your Mac. The app makes no network connections. It only reads how much data your Mac transfers, not what it is or where it goes.

---

## Requirements

- macOS 27 or later
- **Power values** need a Mac that reports its power consumption to macOS. This works on current Apple silicon Macs, including **desktops without a battery** such as the Mac mini. On Macs that don't report it, the power value simply shows "Not available"; everything else works as usual.
- **GPU values** (usage and memory) come from the graphics driver. If it doesn't report them, the panel shows "Not available" and the history has no GPU chart. Recording begins with version 1.0; older history shows the total memory only.
- **Top 5 programs:** 100% means all CPU cores together (Activity Monitor counts each core as 100%). macOS doesn't reveal the CPU usage of system processes such as WindowServer, so they are missing from the CPU list; the GPU list includes them. For the history, System & Power Monitor takes a reading every 10 seconds, so programs that run for only a few seconds can be missed. There is no memory list, because sandboxed apps can't read how much memory other programs really use.

---

## Installation

1. Download the **DMG file** (`SystemPowerMonitor-….dmg`) from the [latest release](https://github.com/Scharmen/IosSystemMonitor/releases).
2. Open the DMG and drag **System & Power Monitor** onto the **Applications** folder.
3. Open System & Power Monitor from your Applications folder. It appears in the **menu bar** (top right), not in the Dock.

**Updating from SystemInfo (0.5 or earlier)?** The app was renamed. Quit SystemInfo and move it from Applications to the Trash before you open the new app. Your history and settings are kept. If the old app started at login, tick **Start at Login** again.

The app is signed with an Apple Developer ID and checked by Apple. The first time you open it, macOS only asks whether you want to open an app downloaded from the internet.

### Start automatically at login (optional)

Tick **Start at Login** in the panel. Untick it to remove System & Power Monitor from your login items again. You can also manage it in **System Settings → General → Login Items & Extensions**.

The **?** next to it explains how it works. If macOS refuses (*"Operation not permitted"*), the panel shows what to do. You can also add System & Power Monitor yourself: in **System Settings → General → Login Items & Extensions**, click **+** under *Open at Login* and choose System & Power Monitor.

---

## Using System & Power Monitor

| What you want | How |
|---|---|
| See all values | Click the System & Power Monitor item in the menu bar |
| Change what's in the menu bar | Click **CPU / GPU / RAM / Disk / Network / Power** at the bottom of the panel |
| Change how RAM is shown, or make the menu bar compact | **Settings… → Menu Bar** |
| Open the history | **Show History…** in the panel |
| Look at a short time span in detail | Drag across any chart in the history; **Zoom Out** in the toolbar goes back |
| Look at an earlier time | The arrows in the history toolbar, or swipe sideways over a chart |
| See energy use and cost | **Energy** in the sidebar of the history window |
| Set your electricity price | **Settings…** in the panel (or the gear in the history window) |
| Set how long history is kept | **Settings… → History Storage → Keep history for** |
| Delete all history | **Settings… → Clear History…** |
| Start at login | Tick or untick **Start at Login** in the panel |
| Quit | **Quit** in the panel (or ⌘Q while the panel is open) |

### About energy and cost

Energy totals add up the recorded power values, including sleep, for the time span selected in the toolbar. They only cover time System & Power Monitor has recorded, and no further back than your **Keep history for** setting, so a full year needs a longer setting. If the time span isn't fully covered, the Energy page says how much of it was recorded.

### About sleep and power

While your Mac sleeps, macOS pauses all apps, so nothing can be measured *live* during sleep. System & Power Monitor therefore reads your Mac's built-in energy counters right before it falls asleep and again after it wakes up. From the difference it calculates:

- **Energy used** during the sleep, in watt-hours (Wh)
- **Average per hour** of sleep (Wh per hour, which is the same as the average watts)

This is calculated for sleeps of at least 15 minutes and appears 1–3 minutes after waking.

---

## Building from source

You need **Xcode 27** or later.

```bash
git clone https://github.com/Scharmen/IosSystemMonitor.git
cd IosSystemMonitor
open SystemInfo.xcodeproj
```

Then press **⌘R** to build and run.

To create the installable DMG and ZIP yourself:

```bash
./scripts/build-release.sh
```

The script signs with your **Developer ID Application** or **Apple Development** certificate if you have one, so that macOS recognizes a new version as the same app. The certificate's name is readable in the finished app. To sign without a certificate, run it with `SIGN_IDENTITY=-`; **Start at Login** can then fail after an update.

To have Apple notarize the app, so that it opens without a warning, you need a Developer ID certificate. Save your login once with `xcrun notarytool store-credentials <name>`, then run the script with `NOTARY_PROFILE=<name>`.

The files are written to the `dist/` folder. The script needs Python 3 and an internet connection for the two small packages that lay out the DMG window. The window's background comes from `scripts/make-dmg-background.py`, its layout from `scripts/dmg-window.py`.

### Project structure

| File | Purpose |
|---|---|
| `SystemMonitor.swift` | Reads CPU, GPU, memory, disk and power from macOS |
| `CoreUsage.swift` | Measures each CPU core and draws the core bars |
| `NetworkUsage.swift` | Measures the network traffic and draws the panel's network section |
| `DiskUsageRow.swift` | The panel's disk section |
| `TopPrograms.swift` | Finds the programs that use the most CPU and GPU |
| `ProgramRecorder.swift`, `ProgramSample.swift` | Record which programs use the most CPU and GPU, in a separate database file |
| `UptimeRecorder.swift` | Records when the Mac was started and how long it ran, in a separate database file |
| `HistoryRecorder.swift` | Saves values every 30 seconds, condenses old data, tracks sleep |
| `MetricSample.swift` | The data model for one stored value (SwiftData) |
| `History/HistoryView.swift` | The history window: sidebar, toolbar and time span |
| `History/HistoryStore.swift` | Which time span is shown; zooming, paging and panning |
| `History/HistoryLoader.swift` | Reads the database in the background and prepares charts, totals and energy bars |
| `History/HistoryModels.swift` | The value types the history window works with |
| `History/OverviewPage.swift`, `ProgramsPage.swift`, `NetworkPage.swift`, `EnergyPage.swift`, `SleepPage.swift`, `UptimePage.swift` | The six pages of the history window |
| `History/MetricChart.swift` | One chart with tooltip, zoom selection and min–max band |
| `History/MouseTrackingView.swift` | Mouse position and dragging over a chart |
| `History/GapTimeline.swift` | The squeezed time axis for "Hide gaps" |
| `SettingsView.swift` | The Settings window: menu bar look, electricity price and history storage |
| `AppWindows.swift` | Brings the History and Settings windows to the front |
| `DemoData.swift` | Debug builds only: generated history for trying things out and for screenshots |
| `MenuBarLabel.swift` | What's drawn in the menu bar |
| `ContentView.swift` | The panel that opens from the menu bar |
| `MenuBarSettings.swift` | Menu bar options and RAM display formats |

### Where is the data stored?

```
~/Library/Containers/KraemerHome.SystemInfo/Data/Library/Application Support/
```

---

## License

[MIT](LICENSE) © 2026 Kevin Krämer
