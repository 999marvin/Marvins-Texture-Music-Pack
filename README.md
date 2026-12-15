# Marvin’s Texture & Music Pack

The [complete v0.2.0 ZIP](https://github.com/999marvin/Marvins-Texture-Music-Pack/releases/tag/v0.2.0) includes the command-line installer and the assets. The private release contains 402 active pack files and 105 additional variants and earlier custom assets. The installer uses the active set automatically.

## Install

Extract the named release ZIP. Open PowerShell in the extracted folder, close the game and launcher, then run:

```powershell
.\Start-Installer.cmd -Action Preview
.\Start-Installer.cmd -Action Install
```

The installer detects the typical Windows Retro Rewind and WiiCompiled setup. Pass `-Installation 'D:\Games\CT-MKWII'` for a custom installation. Pass `-Components Music,Textures` to install a subset. Without that option, the installer selects all compatible components.

The add-on assets go into a dedicated `MarvinsTextureMusicPack` folder next to `RetroRewind6`. The installer adds a separate enabled Riivolution option to the existing pack XML and, if present, the launcher’s XML. Your original game archives, existing MyStuff folder, and saves stay in place. The older WiiCompiled UI assets are routed as fallbacks in the **Retro Rewind** launch profile.

## Update and rollback

```powershell
.\Start-Installer.cmd -Action Repair
.\Start-Installer.cmd -Action Restore
.\Start-Installer.cmd -Action Restore -File MarvinsTextureMusicPack/Music/offline_bg.brstm
.\Start-Installer.cmd -Action Uninstall
```

**Repair** compares the bundled files and reapplies the add-on routes to the current compatible XML. The installer verifies hashes and keeps the pre-write copies and recovery receipts under `%LOCALAPPDATA%\Marvins-Texture-Music-Pack\Recovery`. Keep the release ZIP outside the update folders.

**Restore** without a file lists tracked files. **Uninstall** restores the routing first, then removes or restores add-on files that still match the installer’s last write. If external changes left the add-on routing in an edited XML, the installer asks for a repair before it uninstalls.

The validated initial route is **Retro Rewind 6.13.5**. The optional WiiCompiled fallback assets check for **WiiCompiled setup 0.9.6**. A newer Retro Rewind version needs a verified routing profile before the installer writes files. This is a Windows command-line installer. The Ally X is an additional in-game verification target.

## Contents

- [Active asset manifest](Assets/Bundle.csv) and [extras manifest](Assets/Extras.csv)
- [Bundle layout and provenance](Assets/README.md)
- `Tools\Start-Capture.cmd` for pre-update snapshots and cross-device comparisons
- [MIT license for the installer code](LICENSE)

The game-derived assets are in the private release. The installer code license does not grant redistribution rights for those assets.
