# Changelog

## 0.2.10

- Fix the exclusive update lock and exercise the complete update transaction before publishing.

## 0.2.9

- Check stable GitHub releases on launch. Use U for manual checks and A to opt into automatic installation.
- Verify update ZIPs, preserve the base bundle and back up changed files. Reapply your profile after updating.
- Build installer releases and cumulative texture additions from GitHub without the full pack.

## 0.2.8

- Build the MKDD race HUD on Retro Rewind 6.14.3 using the existing pack. Keep localized messages, results and menu controls from each installed archive. Skip unknown HUD variants.
- Keep the 6.14.0 item-box fix and the 0.2.7 controller dialog fixes.

## 0.2.7

- Repair the controller disconnect panel in eight verified MKDD menus. Match the W056 layout and its own two textures together.
- Restore the multiplayer backdrop and stop overriding Award and Present. Keep older overlays restorable.

## 0.2.6

- Applied the existing GCN message box style to matching dialogs in Race, Title, Award and Present, including the online waiting screen.
- Matched the multiplayer menu's dimmed backdrop to the Globe theme.
- Added the generated dialog overlays to previews, recovery and XML diagnostics.

## 0.2.5

- Added support for Retro Rewind 6.14.3 and WiiCompiled setup 0.9.15.
- Preserved the updated language archives and race HUD while applying the verified MKDD item-box layout.
- Added checks for an outdated Retro Rewind install and a mismatched WiiCompiled build to the diagnostics menu.
- Restored [credits](credits.md) and their music and course inventories.

## 0.2.4

- Restored the saved MKDD item-box placement on Retro Rewind 6.14.0 through separate Riivolution overlays generated from each installed race archive.
- Added console pages for file previews, diagnostics, restore selection, and operation results.
- Saved per-file outcomes and skip reasons to viewable operation logs.
- Added a warning when a game update or external edit changes the registered routing.

## 0.2.3

- Added the Retro Rewind 6.14.0 routing profile and recognized WiiCompiled setup 0.9.11.
- Kept the updated 6.14.0 race HUD, isolated its texture folder from earlier imports, and preserved the original music path casing.
- Added SHA-256 checks for the 32 verified stock course slots before turning on the offline overrides.

## 0.2.2

- Added the blue Windows PowerShell launch experience, a live scan, and an interactive console menu.
- Gave the standard and offline course profiles separate menu actions. The standard profile disables the add-onâ€™s course routes.
- Replaced full tables during apply with scan and operation progress. Explicit previews still list each file.
- Moved the open-game and launcher check ahead of the write plan and report the blocking process names.

## 0.2.1

- Added the recovered 32-course set as an opt-in CLI test. It routes the verified Retro Rewind slot numbers and their matching base-game course names.
- Added `-Action Diagnose` for read-only inspection of the latest launch log, XML defaults, and course routes.

## 0.2.0

- Bundled the desktopâ€™s active custom music, textures, and interface archives, plus a separate library of earlier variants.
- Replaced the graphical installer with a command-line preview, install, repair, restore, and uninstall.
- Installed the pack into a separate add-on folder and generated Riivolution routes for the installed Retro Rewind build.
- Added SHA-256 verification against the active bundle manifest and kept rollback data outside the update folders.

## 0.1.0

- Added the Windows installer with selective local imports, destination previews, file status updates, progress, and a live log.
- Added Retro Rewind and WiiCompiled detection, version checks, and optional managed UI imports.
- Added verified backups, cached repair assets, per-file restore, and full pack uninstall.
- Added Linus to the progress bar and a double-click launcher for Windows PowerShell.
- Included the read-only installation capture and cross-device comparison tool.
