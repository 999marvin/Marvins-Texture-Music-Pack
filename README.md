# Marvinâ€™s Texture & Music Pack

**Installer v0.2.10** includes the MKDD race HUD and GCN dialogs for Retro Rewind 6.14.3 and WiiCompiled 0.9.15. [Music, course and object credits](credits.md) include source links and notes on uncertain matches.

## Install

1. Already have the extracted pack? Keep its `Assets\Bundled` folder. For a first installation, start with the [full v0.2.4 bundle](https://github.com/999marvin/Marvins-Texture-Music-Pack/releases/tag/v0.2.4).
2. Download the **installer update** from [the latest stable release](https://github.com/999marvin/Marvins-Texture-Music-Pack/releases/latest). Extract its contents over the pack, merge folders and replace older scripts. `Start-Installer.cmd` and `Assets` should be side by side.
3. Close the game and launcher. Run `Start-Installer.cmd` and choose **1** to install or repair the standard profile. Course overrides are off by default.

## Automatic updates

Starting with **0.2.10**, opening the menu checks GitHub for a newer stable release. **U** checks again. Choose **Y** to update or press Enter to keep using your copy. **A** turns automatic installation on or off for this pack folder. It starts off. If GitHub is unreachable, the local installer still works.

The updater checks the release ZIP size and SHA-256 against GitHub's metadata. It validates the paths, manifest version and changed texture hashes before replacing files. It backs up replaced files under `Update-backups` and rolls back a failed replacement. Move conflicting personal textures aside if prompted. Checksums protect against a corrupted download. Trust in the publisher still depends on the security of this GitHub account.

After an update, reopen the installer and reapply the same profile to copy changes into your game. Use **1** for standard or repeat your individual selections. This step keeps offline courses and personal choices under your control. The updater does not update Retro Rewind itself. For the command line, `-Action CheckUpdate` only checks and `-Action Update` installs the newer pack files.

## Publish an update

**Without AI:** Put a finished, shareable SZS file in [Updates/Textures](Updates/Textures/README.md). GitHub's **Add file > Upload files** works for small files. Use the exact game filename. Keep previous additions there for players skipping releases. This is a cumulative update over the original bundle. Leave `Assets/Bundled` out of Git.

**With AI:** Give the assistant the file, the exact game slot, the supported Retro Rewind version and your intended result. For example:

> Check this SZS against my 6.14.3 texture slot, stage it in Updates/Textures, update the credits, build a test ZIP and verify the preview. Wait for me to test the game before publishing.

For a new course, UI layout or component, ask for a compatibility check and the routing changes it needs. Keep mod credits and only publish assets you have rights to share.

1. Commit the additions and credits first. In a checkout, run `.\Tools\Build-Update.ps1` to create an installer ZIP in `dist`. Extract over a separate copy of the original full pack, then run `.\Start-Installer.cmd -Action Preview`. Check the texture component and test your work in-game. You can also use **Actions > Publish pack update > Run workflow** on a test branch to build a test artifact without publishing.
2. When ready, update the changelog and change `version` in [Manifest.json](Manifest.json) to a new, higher number such as `0.2.11`. Commit that change to `main` **last**. Each new version publishes once. For a fix, use a higher version.
3. Check [Actions](https://github.com/999marvin/Marvins-Texture-Music-Pack/actions/workflows/release.yml) for passing tests and the release link. Users can skip versions. The release includes the installer and the files in `Updates/Textures`. The original bundle stays separate.

## GCN dialogs

The standard profile pairs the controller disconnect window with its own matching border and background in Channel, Event, Globe, MenuMulti, MenuOther, MenuSingle, Race and Title. Race and Title also use the pack's matching message windows. Multiplayer retains its original backdrop. Award and Present use their underlying archives. Choose **4** to preview or **5** to check routing.

RetroUI builds separate copies in `MarvinsTextureMusicPack\Dialogs`. The installer verifies each window's layout and textures together and skips unfamiliar combinations. It preserves controller artwork, animations and unrelated screens. On 6.14.3 the race overlay uses the local WiiCompiled game archive. Reapply the standard profile after updating the game.

## Login error 22010

Open WheelWizard to update Retro Rewind. Start Retro Rewind through WheelWizard once so WiiCompiled can rebuild if needed. Then close both apps and use **1** to repair the add-on. The installer only manages the add-on.

Choose **5** to compare the installed version with the official Retro Rewind update feed and check whether WiiCompiled was built with the installed `Code.pul`. The local checks still run if the feed is unavailable.

## Command-line installation

Run these commands from the extracted pack folder to preview and apply the standard profile.

```powershell
.\Start-Installer.cmd -Action Preview
.\Start-Installer.cmd -Action Install
```

The installer detects the typical Windows Retro Rewind and WiiCompiled setup. Pass `-Installation 'D:\Games\CT-MKWII'` for a custom installation. Pass `-Components Music,Textures` to install a subset. Without that option, the installer selects all compatible components.

The add-on assets go into a dedicated `MarvinsTextureMusicPack` folder next to `RetroRewind6`. The installer adds a separate enabled Riivolution option to the existing pack XML and, if present, the launcherâ€™s XML. Your original game archives, existing MyStuff folder, and saves stay in place. The older WiiCompiled UI assets are routed as fallbacks in the **Retro Rewind** launch profile.

Previews, diagnostics, and installation results have their own console screens. Use **F** to browse the files, **S** to review skips and their reasons, and **L** for the operation log. The main menuâ€™s **8** opens recent logs. Logs include the relative paths, results, verified backup locations, and any errors. Find them under `%LOCALAPPDATA%\Marvins-Texture-Music-Pack\Logs`.

## Test the recovered courses offline

Choose **2** in the menu to enable the 32 recovered course overrides. Choose **1** before joining online play. This switches the routing back to the standard profile while keeping the music and visual components installed. The menu shows when its course routes are present in the XML.

The same profiles can be applied from an existing terminal.

```powershell
.\Start-Installer.cmd -Action Preview -IncludeCourseOverrides
.\Start-Installer.cmd -Action Install -IncludeCourseOverrides
```

The installer checks the [named and numbered track mappings](Assets/CourseRoutes.json) and verifies all 32 original numbered tracks before applying course overrides. Launch through your usual Retro Rewind shortcut. After launching, choose **5** in the menu or run `.\Start-Installer.cmd -Action Diagnose` to see the loaded XML, active patch count, and installed course routing.

Run `.\Start-Installer.cmd -Action Repair -IncludeCourseOverrides` to reapply the test set after a compatible update. Run Install without the switch to return to the default routing, or use Uninstall to restore the previous XML and remove the add-on files.

## Update and rollback

```powershell
.\Start-Installer.cmd -Action Repair
.\Start-Installer.cmd -Action Restore
.\Start-Installer.cmd -Action Restore -File MarvinsTextureMusicPack/Music/offline_bg.brstm
.\Start-Installer.cmd -Action Uninstall
```

**Repair** compares the bundled files and reapplies the add-on routes to the current compatible XML. Retro Rewind updates can regenerate the XML. The installer checks the routing against the last receipt at startup and alerts you when it changes. The installer verifies hashes and keeps the pre-write copies and recovery receipts under `%LOCALAPPDATA%\Marvins-Texture-Music-Pack\Recovery`. Keep the release ZIP outside the update folders.

**Restore** without a file lists tracked files. **Uninstall** restores the routing first, then removes or restores add-on files that still match the installerâ€™s last write. If external changes left the add-on routing in an edited XML, the installer asks for a repair before it uninstalls.

The installer supports **Retro Rewind 6.13.5, 6.14.0 and 6.14.3**. WiiCompiled fallback assets require **setup 0.9.6, 0.9.11 or 0.9.15**. On 6.14.3 the installer uses the verified game_image folder in the bundled RetroUI race archive for the timer, speedometer, lap count, position, item box and input display. It copies messages and every other non-HUD file from the corresponding installed archive. On 6.14.0 only the item-box placement changes. Version 6.14.3 also keeps the updated language archives. The older race HUD files remain available for 6.13.5. Other Retro Rewind versions need a verified routing profile before the installer writes files.

## Contents

- [Active asset manifest](Assets/Bundle.csv) and [extras manifest](Assets/Extras.csv)
- [Bundle layout and provenance](Assets/README.md)
- `-Action Diagnose` for the latest WiiCompiled launch log and XML routing state
- `Tools\Start-Capture.cmd` for pre-update snapshots and cross-device comparisons
- [MIT license for the installer code](LICENSE)

The game-derived assets are in the private release. The installer code license does not grant redistribution rights for those assets.
