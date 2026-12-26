# StatBar

StatBar is a native macOS menu bar system monitor for Apple Silicon and macOS 14+. It displays customizable live telemetry in the menu bar and provides a complete, multi-theme system dashboard with built-in GitHub updates.

## What's New in 1.1.0

- **Strengthened Fan Safety & Control**: Apple Silicon automatic-mode restoration resets both per-fan mode keys (`F<id>Md`) and `Ftst`; continuous 95°C thermal failsafe now runs inside `heartbeat` and `watchdog` during manual holds; fan curves yield back to macOS 0 RPM fan stop at `0%`; manual slider overrides disable curve fighting; editable curve temperatures with live curve preview.
- **Verified Telemetry Accuracy**: Correct Apple Silicon E/P core topology from `IODeviceTree` with overflow-safe unsigned 32-bit tick deltas; deduplicated HID die sensors preserving peak hot-spot temperatures; Activity Monitor–aligned Memory accounting (`App + Wired + Compressed` vs `Cached Files`); 64-bit network byte counters (`NET_RT_IFLIST2`) with OS primary-interface routing; fixed GPU model name and `0–100%` utilization scaling; fixed Apple Silicon `BatteryData` health readout; Finder-aligned disk capacities and external-drive fallback; timezone-aware, null-safe Open-Meteo weather parsing with built-in city search.
- **Built-In Update Checker & In-App Installer**: Automatic and manual GitHub Releases check, update notifications, release notes preview, native DMG download with live progress, CryptoKit SHA-256 checksum verification, and atomic in-app swap & relaunch.
- **6 Visual Themes & 3 Interface Layouts**: Switch live between *Frost Glass*, *Midnight Obsidian*, *Aurora Mesh*, *Warm Paper*, *Solar Amber*, and *Terminal Mono*; choose *Standard Sidebar*, *Compact HUD*, or *Telemetry Cockpit* (with live circular dial gauges); customize menu bar items (Temperature, Fans, CPU %, Network) and style (*Compact Stacked*, *Capsule Pill*, *Clean Inline*).

## Features

- Total and per-core E/P CPU usage, cluster averages, 1/5/15-minute load averages, uptime, sortable active processes (CPU & Memory), and switchable history charts
- GPU model name, Device/Renderer/Tiler utilization, and in-use system memory via IORegistry
- Activity Monitor–aligned Memory usage (`App`, `Wired`, `Compressed`, `Cached`, `Swap`) with stacked breakdown bar and pressure state
- Capacity for all mounted volumes (Finder base-10 units), system-drive S.M.A.R.T. status, and per-drive physical I/O rates
- Primary active network interface routing, 64-bit cumulative totals, Wi-Fi SSID, private IP, live throughput, multi-interface status, and optional public IP lookup
- Internal battery charge, AC/charging state, remaining time, hardware health, cycles, signed current, voltage, power, and compatible Bluetooth-device batteries
- Deduplicated Apple Silicon HID + AppleSMC temperature, power, voltage, and current sensors with live search
- Every exposed fan, individual manual RPM, individual or global automatic mode, and an editable three-point temperature curve with live graph
- Hardware minimum/maximum RPM limits, continuous 95°C thermal failsafe during manual holds, and a 45-second launchd failsafe watchdog
- Live 1-second multi-time-zone world clocks (add/remove inline), chronologically sorted 7-day calendar events, Open-Meteo city search, timezone-aware hourly/weekly weather, sunrise, sunset, and moon phase
- Built-in GitHub update check, notifications, SHA-256 verification, and one-click in-app install & relaunch
- 6 visual themes, 3 interface layouts, and 3 menu bar styles
- Local settings only, with no analytics, ads, or telemetry

## Build and Run

### Download the macOS app

Download the latest `StatBar-…-AppleSilicon.dmg` from [GitHub Releases](https://github.com/boyuhappy2018-eng/StatBar/releases/latest). Open the DMG, drag **StatBar** to **Applications**, then launch it from Applications. Requires an Apple Silicon Mac and macOS 14 or later.

This community build is ad-hoc signed and has not been notarized by Apple. On first launch, macOS may block it. If you trust this download, try opening StatBar once, then go to **System Settings → Privacy & Security → Open Anyway** and confirm. Do not disable Gatekeeper system-wide. The release includes a SHA-256 checksum for verifying the downloaded DMG (which the built-in updater verifies automatically).

### Build from source

Requirements:

- Apple Silicon Mac running macOS 14 or later
- Xcode Command Line Tools or Xcode with a compatible macOS SDK
- A macOS 26 SDK only if you want the optional Control Center launcher

```sh
git clone https://github.com/boyuhappy2018-eng/StatBar.git
cd StatBar
./build.sh
open build/StatBar.app
```

To install it in the current user's Applications folder and launch it:

```sh
./install.sh
```

To create a redistributable DMG from the current source:

```sh
./package-dmg.sh
```

The DMG and its SHA-256 checksum are written to `dist/`.

On macOS 26, if StatBar does not appear after its first launch, allow it under System Settings → Menu Bar.

## Fan Control

Reading SMC data does not require administrator privileges. The first attempt to enable fan writes asks for macOS administrator authorization and installs:

- `/Library/PrivilegedHelperTools/com.statbar.SMCHelper`
- `/Library/LaunchDaemons/com.statbar.fan-watchdog.plist`

The helper accepts only constrained fan commands; it cannot execute arbitrary paths or write arbitrary SMC keys. Quitting StatBar restores automatic control. Both the 10-second heartbeat and the 15-second launchd watchdog continuously enforce the 95°C thermal failsafe while fans are forced, and the watchdog restores automatic control after a crash or more than 45 seconds without a heartbeat. The helper can be upgraded or removed from Settings.

Fan control always carries hardware risk. Apple does not expose a supported third-party fan-write API, and some chips or firmware may reject SMC writes. StatBar never bypasses the RPM range reported by the hardware.

## Security

The privileged helper is optional and required only for fan writes. In-app updates verify the published `.sha256` checksum before staging any downloaded disk image. See `SECURITY.md` before enabling or modifying fan control.

The original StatBar code is published without an additional project license. Third-party portions retain their respective licenses.

The AppleSMC compatibility layer includes adapted code from the MIT-licensed Stats project. See `THIRD_PARTY_NOTICES.md`.
