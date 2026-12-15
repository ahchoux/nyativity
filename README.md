# Nyativity

A tiny always-on-top Mac focus timer. A ring shows your Pomodoro/focus time with a calico cat inside. The app checks
which app or website you're on, compares it with your goal (e.g. job search, coding), and the cat reacts when you drift.

## Features
- Floating ring timer with a drawn calico cat (or a plain donut timer when cat reactions are off)
- Focus/break sessions (25/50/60 min or custom, 5/10/15 min breaks)
- Tracks the frontmost app and the active browser tab (Chrome, Safari, Arc, Brave, Edge, ...; Firefox via window title)
- Goals with allowed apps and websites; "This is fine" (session) and "Always allow" (permanent)
- Reads macOS Calendar (Google, iCloud, Notion Calendar via sync) and compares plan vs. what happened
- Today and 7-day stats with charts; quick to-do list
- All data stays local in `~/Library/Application Support/Nyativity/`

## Build and run
Requires macOS 14+ and Xcode / Swift 5.9+.

```bash
./install_app.sh   # build, sign, install to /Applications and launch
./build_app.sh     # build only (output in ./build)
```

The build signs with your Apple Development certificate if one is found (override with `SIGN_IDENTITY`), so macOS keeps
the Automation / Calendar / Accessibility permissions across rebuilds. Without a certificate it falls back to ad-hoc
signing and permissions will be re-requested after each rebuild.

## Developer helpers
```bash
.build/release/Nyativity --render-cats <dir>      # PNG of each cat mood
.build/release/Nyativity --render-stats <dir>     # Stats charts with sample data
.build/release/Nyativity --render-controls <dir>  # controls popover
```

## Layout
- `Sources/Nyativity/TimerModel.swift`: session state, drift logic, recording
- `Sources/Nyativity/ActivityMonitor.swift`: app/tab detection and on-task classification
- `Sources/Nyativity/CalendarService.swift`: EventKit and plan-vs-actual
- `Sources/Nyativity/CatView.swift`: the cat artwork (vector paths)
- `Sources/Nyativity/StatsView.swift`, `ControlView.swift`, `SettingsView.swift`, `RootView.swift`: UI
