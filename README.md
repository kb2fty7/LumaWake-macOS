# LumaWake

Keep your Mac awake while a build, download or other long task finishes. Let the display go dark, keep it on or turn it off right away.

**macOS 14 or later** · Apple Silicon and Intel · SwiftUI · by **yuhware**

[Download PKG](https://github.com/kb2fty7/LumaWake-macOS/releases/download/v1.0/LumaWake-1.0.pkg) · [Download DMG](https://github.com/kb2fty7/LumaWake-macOS/releases/download/v1.0/LumaWake-1.0.dmg) · [SHA-256 checksums](https://github.com/kb2fty7/LumaWake-macOS/releases/download/v1.0/SHA256SUMS.txt)

![A moonlit bay with lights on the shore](Bay.png)

## Install

Quit any running copy of LumaWake, then choose one installer.

- **PKG** installs LumaWake in your own Applications folder (`~/Applications`).
- **DMG** lets you drag LumaWake into the shared Applications folder (`/Applications`). Eject the disk image when the copy finishes.

The app uses a local ad hoc signature. The installers have no Developer ID signature or Apple notarization, so macOS may block them. You can also [build from source](#build-from-source).

## Start a session

1. Choose a duration below the clock. Sessions can run for 15 minutes to 8 hours, or until you stop them.
2. Choose **Lid open** to prevent idle sleep while the lid is open. Closing the lid lets macOS handle sleep normally. If the Mac stays awake with an external display, LumaWake pauses its sleep prevention. The timer keeps running.
3. Choose **Always** if you need the Mac to keep working with the lid closed. This mode requires administrator approval. Click **Start** and wait for the session to begin before closing the lid.
4. Minimize the window to keep working. Use the moon in the menu bar to reopen LumaWake, turn off the display or end the session. Closing the window ends the session and quits the app.

You can change the display setting during a session.

| Display setting | Behavior |
| --- | --- |
| Keep On | Keeps active displays on for the session. |
| Turn Off | Puts the displays to sleep once, then returns to System Timer. Move the mouse or press a key to wake them. |
| System Timer | Lets macOS turn off the displays on its normal schedule while the Mac stays awake. |

## Closed-lid operation

**Keep your Mac on a well-ventilated surface. Never put an awake Mac in a bag.** The built-in display stays off with the lid closed. Check the battery or connect power before leaving a long task running.

Always mode temporarily sets `pmset -a disablesleep 1`. A helper monitors the session and restores sleep when it ends. LumaWake declines to change this setting if sleep is already disabled.

After an unexpected shutdown, check the setting with `pmset -g | grep SleepDisabled`. If no session is active, the value is still 1 and you did not intentionally disable sleep elsewhere, run `sudo pmset -a disablesleep 0` to restore sleep.

## Languages

LumaWake follows the preferred language order in macOS and falls back to English. You can also choose a language specifically for LumaWake in **System Settings → General → Language & Region → Applications**. Reopen LumaWake after a change.

English · Deutsch · Español · Français · Italiano · Polski · Português · Türkçe · Русский · Українська · 简体中文 · 繁體中文 · 日本語 · 한국어

## Privacy

LumaWake runs locally. It uses system power management APIs and tools, with no analytics, network requests or third-party dependencies. macOS handles the administrator prompt.

## Build from source

Use Xcode with the macOS SDK and Apple command line tools. Run these commands from the repository root.

```sh
bash build.sh
open build/LumaWake.app
```

The build script compiles both architectures, combines them with `lipo`, bundles the translations, signs the app locally and verifies the signature.

### Create installers

```sh
bash package-pkg.sh build/LumaWake.app dist/LumaWake-1.0.pkg
bash package-dmg.sh build/LumaWake.app dist/LumaWake-1.0.dmg
(cd dist && shasum -a 256 LumaWake-1.0.pkg LumaWake-1.0.dmg > SHA256SUMS.txt)
```

### Run checks

After building the app, keep the lid open and run the following. The checks verify the translations and briefly prevent idle sleep to test display modes, timed and unlimited sessions, and cleanup. They do not request administrator access.

```sh
swiftc -parse-as-library -swift-version 5 Test.swift L10n.swift Session.swift ClosedLid.swift -o build/test
build/test
```
