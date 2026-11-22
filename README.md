> Made with Vibe Coding (DeepSeek V4.1 Flash 1017 / OpenCode)

<p align="center">
  <img src="docs/images/icon.png" width="128" alt="SwiftFan icon">
</p>

<h1 align="center">SwiftFan</h1>

<p align="center">A lightweight fan control app for macOS, built with Swift and SwiftUI.</p>

<p align="center">
  <img src="https://img.shields.io/badge/Swift-5.9-F05138?logo=swift&logoColor=white" alt="Swift 5.9">
  <img src="https://img.shields.io/badge/macOS-13%2B-000000?logo=apple&logoColor=white" alt="macOS 13+">
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-2ea44f" alt="MIT License"></a>
</p>

<p align="center">
  <strong>English</strong> · <a href="README.zh-CN.md">简体中文</a>
</p>

---

## Screenshots

<p align="center">
  <img src="docs/images/menu-bar-en.png" width="300" alt="Menu bar panel">
</p>

<p align="center"><em>Menu bar panel — mode, live readings, and quick actions</em></p>

<p align="center">
  <img src="docs/images/main-window-en.png" width="720" alt="Main window">
</p>

<p align="center"><em>Main window — dashboard, fan curves, sensors, and diagnostics</em></p>

> The interface is available in English and Simplified Chinese, and follows the system language.

## Features

- **Menu bar first** — always available without opening a window.
  - Left click: quick panel. Right click: main window.
  - Five display styles: icon only, icon + temperature, icon + RPM, icon + temperature + RPM, temperature + RPM.
  - Optional temperature color bands (blue / green / orange / red).
- **Temperature-based fan curves** — interpolate a target speed from the current temperature.
  - Built-in presets: Quiet, Balanced, Performance.
  - Curve editor with draggable points and double-click to add points.
  - Inline warning above 3000 RPM instead of a modal dialog.
- **Manual and system modes** — hold a fixed percentage, or release control back to macOS.
- **Live sensors** — primary temperature, per-fan RPM, and a sensor list with color-coded values.
- **Diagnostics page** — SMC data source, helper status, and polling information.
- **Adaptive polling** — separate intervals for menu bar collapsed, menu bar open, and main window, each with its own reset button.
- **Root helper** — a small LaunchDaemon writes fan speeds through a Unix socket.

## Requirements

- macOS 13 or later
- Swift 5.9 or later
- Xcode 15 or later (for release builds / Archive)
- Optional: [XcodeGen](https://github.com/yonaskolb/XcodeGen) to regenerate the Xcode project

## Getting Started

### SPM (everyday development)

```bash
git clone https://github.com/whynbnb/SwiftFan.git
cd SwiftFan

./scripts/run.sh               # build and launch
./scripts/install-helper.sh    # install the root helper (needed to write fan speeds)
./scripts/package-app.sh       # package a simple .app into dist/
```

Or build manually:

```bash
swift build -c release
.build/release/SwiftFan
```

### Xcode (release)

```bash
./scripts/generate-xcode.sh    # first time, or after editing project.yml
open SwiftFan.xcodeproj
# Scheme: SwiftFan → Product → Archive

# Or archive from the command line:
./scripts/archive-xcode.sh
```

### Why is a helper required?

On Apple Silicon, writing fan keys (`F0Md` / `F0Tg`) from a normal user process returns `kIOReturnNotPrivileged` (`0xe00002c1`). SwiftFan therefore ships `SwiftFanHelper`, which runs as a LaunchDaemon and listens on `/var/run/swiftfan.sock`. The app sends `SET` / `RELEASE` commands over that socket.

Inside the app: **Settings → Write Access → Install Helper…** (macOS will ask for an administrator password).

## Usage

| Action | Description |
|--------|-------------|
| Left click the menu bar icon | Open the quick panel |
| Right click the menu bar icon | Open the main window |
| Auto curve | Interpolate target fan speed from temperature |
| Manual | Hold a fixed speed percentage |
| System | Release the SMC override and return control to macOS |

In the main window, open **Curve** to edit the temperature-to-speed curve: drag control points, double-click the canvas to add a point, and select a point to adjust it with the sliders.

### Presets

| Name | Behavior |
|------|----------|
| Quiet | Speeds up only at high temperatures |
| Balanced | Recommended default |
| Performance | Ramps up earlier and higher |

Curves can be added, edited, and removed freely; settings are stored in `UserDefaults`.

## Architecture

```
Sources/SwiftFan/
├── SwiftFanApp.swift          # @main entry point
├── App/AppDelegate.swift      # Menu bar, windows, main menu
├── Models/                    # FanCurve / FanInfo
├── Services/
│   ├── SMCService.swift       # IOKit AppleSMC
│   ├── HelperClient.swift     # Helper installation and socket client
│   └── FanController.swift    # Polling and control logic
└── Views/                     # SwiftUI interface
```

The Xcode project is generated from `project.yml` and shares the same sources as the SPM package.

## Important Limitations

1. **Apple Silicon** — reading temperatures usually works, but writing fan speeds may be restricted by the system. If a write fails, the UI still lets you edit curves and shows the error.
2. **Intel** — writing `F0Md` / `F0Tg` works on most models, sometimes requiring `sudo`.
3. When SMC is unavailable, the app falls back to **demo mode** with simulated temperatures so the UI remains usable.
4. On quit, the app calls `releaseAllFans()` to hand control back to macOS.

## License

[MIT](LICENSE) © 2026 0x574859

SwiftFan writes to SMC fan controls. Use it at your own risk and keep fan speeds within safe limits.
