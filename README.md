# Marvin’s Texture & Music Pack

The [complete v0.2.4 ZIP](https://github.com/999marvin/Marvins-Texture-Music-Pack/releases/tag/v0.2.4) includes the command-line installer and all 507 assets under `Assets\Bundled`. The assets include 402 standard pack files, 32 optional custom course archives, and 73 additional variants and earlier custom assets.

## Install

Extract the named release ZIP and double-click `Start-Installer.cmd`. The launcher opens the blue Windows PowerShell console, scans the installation and bundled files, then displays the menu. Choose **1** for the standard pack, with course overrides disabled. Close the game and launcher before applying file changes.

The small **installer update** ZIP on the release page works with an extracted v0.2.1 through v0.2.3 pack. Extract it over that folder and keep the existing `Assets\Bundled` directory.

Explicit actions still work from an existing terminal.

```powershell
.\Start-Installer.cmd -Action Preview
.\Start-Installer.cmd -Action Install
```

The installer detects the typical Windows Retro Rewind and WiiCompiled setup. Pass `-Installation 'D:\Games\CT-MKWII'` for a custom installation. Pass `-Components Music,Textures` to install a subset. Without that option, the installer selects all compatible components.

The add-on assets go into a dedicated `MarvinsTextureMusicPack` folder next to `RetroRewind6`. The installer adds a separate enabled Riivolution option to the existing pack XML and, if present, the launcher’s XML. Your original game archives, existing MyStuff folder, and saves stay in place. The older WiiCompiled UI assets are routed as fallbacks in the **Retro Rewind** launch profile.

Previews, diagnostics, and installation results have their own console screens. Use **F** to browse the files, **S** to review skips and their reasons, and **L** for the operation log. The main menu’s **8** opens recent logs. Logs include the relative paths, results, verified backup locations, and any errors. Find them under `%LOCALAPPDATA%\Marvins-Texture-Music-Pack\Logs`.

## Test the recovered courses offline

Choose **2** in the menu to enable the 32 recovered course overrides. Choose **1** before joining online play. This switches the routing back to the standard profile while keeping the music and visual components installed. The menu shows when its course routes are present in the XML.

The same profiles can be applied from an existing terminal.

```powershell
.\Start-Installer.cmd -Action Preview -IncludeCourseOverrides
.\Start-Installer.cmd -Action Install -IncludeCourseOverrides
```

The installer checks the verified [named and numbered track mappings](Assets/CourseRoutes.json) for Retro Rewind 6.13.5 and 6.14.0. It verifies the original numbered tracks before applying course overrides. Launch through your usual Retro Rewind shortcut. After launching, choose **5** in the menu or run `.\Start-Installer.cmd -Action Diagnose` to see the loaded XML, active patch count, and installed course routing.

Run `.\Start-Installer.cmd -Action Repair -IncludeCourseOverrides` to reapply the test set after a compatible update. Run Install without the switch to return to the default routing, or use Uninstall to restore the previous XML and remove the add-on files.

## Update and rollback

```powershell
.\Start-Installer.cmd -Action Repair
.\Start-Installer.cmd -Action Restore
.\Start-Installer.cmd -Action Restore -File MarvinsTextureMusicPack/Music/offline_bg.brstm
.\Start-Installer.cmd -Action Uninstall
```

**Repair** compares the bundled files and reapplies the add-on routes to the current compatible XML. Retro Rewind updates can regenerate the XML. The installer checks the routing against the last receipt at startup and alerts you when it changes. The installer verifies hashes and keeps the pre-write copies and recovery receipts under `%LOCALAPPDATA%\Marvins-Texture-Music-Pack\Recovery`. Keep the release ZIP outside the update folders.

**Restore** without a file lists tracked files. **Uninstall** restores the routing first, then removes or restores add-on files that still match the installer’s last write. If external changes left the add-on routing in an edited XML, the installer asks for a repair before it uninstalls.

The installer supports **Retro Rewind 6.13.5 and 6.14.0**. WiiCompiled fallback assets check for **WiiCompiled setup 0.9.6 or 0.9.11**. For 6.14.0, the Retro Rewind UI component builds separate race archive copies with the saved MKDD item-box placement. It preserves the other 6.14.0 HUD resources and checks that each item-box layout matches the verified input. The older race HUD files remain in the release for 6.13.5. Other Retro Rewind versions need a verified routing profile before the installer writes files.

## Contents

- [Active asset manifest](Assets/Bundle.csv) and [extras manifest](Assets/Extras.csv)
- [Bundle layout and provenance](Assets/README.md)
- `-Action Diagnose` for the latest WiiCompiled launch log and XML routing state
- `Tools\Start-Capture.cmd` for pre-update snapshots and cross-device comparisons
- [MIT license for the installer code](LICENSE)

The game-derived assets are in the private release. The installer code license does not grant redistribution rights for those assets.
