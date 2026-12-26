# Security

## Fan-control warning

StatBar can install an optional setuid helper (`StatBarSMCHelper 1.1`) to write fan targets through AppleSMC. Fan control is inherently hardware-sensitive and relies on interfaces that Apple does not document as a supported third-party API.

The helper accepts only fan-list, constrained RPM, automatic-mode, heartbeat, watchdog, and version commands. It verifies local administrator membership, clamps targets to hardware-reported ranges, enforces a continuous 95°C thermal failsafe across `set`, `set-all`, `heartbeat`, and `watchdog` using unified HID + SMC thermal readings, resets both per-fan mode keys and `Ftst` on automatic restore, and restores automatic control after 45 seconds without a heartbeat.

Do not remove these safeguards or run modified fan-control code on hardware you cannot recover. Monitoring remains read-only when the helper is not installed.

## In-app updates

StatBar's built-in updater queries GitHub Releases over HTTPS (`api.github.com/repos/boyuhappy2018-eng/StatBar/releases/latest`), verifies the downloaded DMG against the published `.sha256` checksum asset using CryptoKit SHA-256 before mounting, validates the extracted bundle identifier (`com.statbar.app`), and restores fans to automatic mode before relaunching.

## Reporting a vulnerability

Please report security-sensitive problems privately through the repository owner's GitHub profile rather than opening a public issue. Include the macOS version, Mac model, StatBar commit, and steps to reproduce. Do not include passwords, authorization dialogs, or personal sensor logs unless they are required and redacted.
