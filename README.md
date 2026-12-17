# SkyDriver Test Demo

[English](README.md) | [简体中文](README.zh-CN.md)

**Companion macOS verification target for [SkyPro](https://github.com/tu95/skydriver)** (Apple Silicon / macOS 13+).

A standalone native AppKit test window designed to inspect and validate two macOS system boundaries:

1. **Window Capture Protection (`NSWindow.sharingType`)** — Launches with `sharingType = .none` by default so standard screen-capture APIs omit the window, allowing one-click toggling (`none` ↔ `readOnly`) and a built-in screenshot verification tool to compare native vs. SkyPro-mirrored output.
2. **Input-Event Provenance Inspection (`CGEvent`)** — Monitors every mouse, keyboard, drag, scroll, and `SystemDefined` event delivered to the window, inspects `f41` (`eventSourceUnixProcessID`), `f87` (IOHID sender/device ID), `f42` (`eventSourceUserData`), and `f45` (`eventSourceStateID`), classifies each event neutrally, and writes structured logs consumed by SkyPro's automated E2E suite.

---

## Architecture

```text
├── src/
│   ├── main.swift                  # App entry point
│   ├── ProcessResolver.swift       # libproc / NSRunningApplication PID resolver
│   ├── EventModels.swift           # Typed CGEvent fields, EventVerdict & pure EventClassifier
│   ├── EventLogWriter.swift        # POSIX O_APPEND / in-place O_TRUNC log writer
│   ├── ClickTargetView.swift       # Interactive hit-coordinate pad with color-coded markers
│   └── MainWindowController.swift  # AppKit window, event monitor, controls & screenshot preview
├── resources/
│   └── Info.plist
├── tests/
│   └── test_classifier.swift       # Unit tests for EventClassifier, ProcessResolver & EventLogWriter
├── build.sh
└── Makefile
```

---

## Classification Rules

| Condition | Verdict | Meaning |
|---|---|---|
| `f41 == 0 && f87 != 0 && f42 == 0` | `✅硬件/放行` | Hardware / kernel-originated HID event |
| `f41 != 0` | `🚨合成/告警` | Synthetic event posted by a user-space process (includes corrupted negative PIDs) |
| `f41 == 0 && f87 == 0` (click/key) | `⚠️异常/无f87` | Primary input missing a hardware HID device ID |
| `f41 == 0 && f87 != 0 && f42 != 0` | `⚠️带f42标记` | Carries a non-zero `eventSourceUserData` tag (formatted in hex) |
| Control triggered with no preceding `CGEvent` | `⚡无事件/AX` | Triggered out-of-band (e.g. Accessibility `AXPress` / `AXSetValue`) |

---

## Build, Test & Run

```bash
# Run unit tests (classifier + POSIX log writer)
make test

# Build SkyDriverTestDemo.app (ad-hoc signed)
./build.sh

# Build & install into /Applications
./build.sh --install
open /Applications/SkyDriverTestDemo.app
```

Sign with a local identity if desired:

```bash
CODESIGN_ID="Developer ID Application: ..." ./build.sh
```

---

## End-to-End Verification with SkyPro

1. Launch `SkyDriverTestDemo.app`.
2. Launch [SkyPro](https://github.com/tu95/skydriver) and verify all 3 prerequisites pass (Screen Recording, Accessibility, Kernel Virtual HID).
3. From the SkyPro repository, run:

```bash
python3 tests/run_e2e_suite.py
```

By default, event logs are written to `/tmp/skydriver_testdemo_events.log` (overridable via `SKYPRO_E2E_TARGET_LOG` or `SKYDRIVER_E2E_TARGET_LOG`).

---

## License

[MIT](LICENSE)
