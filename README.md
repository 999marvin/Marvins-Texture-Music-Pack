# Marvin’s Texture & Music Pack

A Windows installer for local Retro Rewind and WiiCompiled music, textures, and optional interface assets. Preview file replacements, watch the installation log, and restore an individual file or uninstall the pack.

## Get started

1. Download `Marvins-Texture-Music-Pack-v0.1.0.zip` from [Releases](https://github.com/999marvin/Marvins-Texture-Music-Pack/releases) and extract it.
2. Close Retro Rewind, WiiCompiled, Wheel Wizard, and Dolphin.
3. Double-click `Start-Installer.cmd`. The launcher starts Windows PowerShell with a process-scoped execution policy. It leaves the user and machine policies as configured.
4. Confirm the detected installation. Use **Browse** if Retro Rewind uses a custom location.
5. Choose an extracted local asset folder, select the components, and click **Preview import**. Review the destination and action before clicking **Install preview**.

The local import layout is documented in [Assets](Assets/README.md). My Stuff music and voices use `.brstm` and `.brsar` files. Textures and models use `.szs` archives. Put the intended overrides directly in `MyStuff`. Managed Retro Rewind and WiiCompiled UI replacements are optional and limited to the paths in [Manifest.json](Manifest.json).

## Update, repair, and restore

The installer stores SHA-256 verified originals, imported copies, and recovery receipts outside Wheel Wizard’s folders. **Technical details** shows the recovery path.

- Use **Preview repair** after an update to compare previously installed selections against the current files. Check the detected versions and review the plan before applying it. If an updater replaced a tracked file, the repair saves that updated file as the new uninstall baseline.
- Use **Review restore** and select one or more files, or use **Uninstall pack** to restore every eligible original and remove files the installer added. A restore skips externally modified files, and managed UI restores also check the recorded build.
- Use **My Stuff → RR** in the appropriate Retro Rewind launch profile for music and textures. **RR Music** is the music-only option in the 6.13.5 XML.

The initial compatibility list is **Retro Rewind 6.13.5** with the expected My Stuff routing and **WiiCompiled setup 0.9.6** for optional WiiCompiled UI replacements. For a newer build, wait for a verified mapping and compatibility entry before applying the pack. Restore receipts created by this installer begin with its first installation. Keep your earlier backup if you already installed assets manually.

For an existing installation, `Tools\Start-Capture.cmd` creates a dated snapshot under Documents. It can compare two installations by taking a reference manifest. Run this from the extracted release folder on the second PC.

```powershell
.\Tools\Start-Capture.cmd -ReferenceManifest .\Manifest.csv
```

In this example, `Manifest.csv` is the snapshot manifest copied from the first PC. Add `-InventoryOnly` to skip copying the files and produce a comparison report.

## License and assets

[MIT](LICENSE) covers the repository’s installer code and original interface art. The release includes the importer and contains no music, game textures, Wii disc data, or saves. Import assets you have permission to use locally.
