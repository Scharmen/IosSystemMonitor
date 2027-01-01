# Support for System & Power Monitor

Questions, problems or ideas? Here are answers to common questions and the way to reach the developer, Kevin Krämer.

## Contact

[Open an issue on GitHub](https://github.com/Scharmen/IosSystemMonitor/issues/new). You need a free GitHub account. Issues are public, so please don't include anything personal.

If something doesn't work, these details help:

- the version, shown at the top right of the panel, e.g. `1.1 (20270101.2145)`
- your Mac model and macOS version, from **Apple menu → About This Mac**
- what you did, what you expected, and what happened instead

## Common questions

### Where is the app after I open it?

In the **menu bar** at the top right of your screen, not in the Dock. Click it to open the panel. If you don't see it, the menu bar may be full: quit another menu bar app, or tick **Compact Menu Bar** once you can open the panel.

### Why does it say "Not available" for power or GPU?

These values come from your Mac. If it doesn't report them, the app can't show them. Everything else works as usual.

### Why is the history empty or incomplete?

The app only records while it's running, one value every 30 seconds. Tick **Start at Login** in the panel so that it always runs. Recording pauses when less than 1 GB of disk space is free.

### Why does Activity Monitor show other CPU percentages?

In System & Power Monitor, 100% means all CPU cores together. Activity Monitor counts each core as 100%.

### Why is a program missing from the CPU list?

macOS doesn't reveal the CPU usage of system processes, so they aren't listed.

### Why can't I see the energy used in a short sleep?

It's only calculated for sleeps of at least 15 minutes, and appears 1–3 minutes after waking.

### How do I show what the energy costs?

Enter your electricity price in **Settings…**, which you open from the panel.

### How do I delete my data?

**Settings… → Clear History…** deletes the recorded history. The [privacy policy](PRIVACY.md) explains what is stored and how to remove everything.

More about all features is in the [README](README.md).
