# Bundled assets

The complete release extracts the payload under `Assets\Bundled`. The installer looks there automatically.

| Folder | Contents |
|---|---|
| `Music` | 75 music and fanfare streams, plus the active sound archive |
| `Textures` | 310 active custom model, texture, and interface archives |
| `RetroUI` | 11 custom Retro Rewind HUD, menu, and German UI archives |
| `WiiUI` | 5 older WiiCompiled UI archives, used as Retro Rewind fallbacks |
| `Extras` | Earlier assets, the original collection, the alternate Fire Mario models, and a distinct Dolphin variant |

The bundle uses the verified desktop snapshot as its primary reference. It excludes 30 proposed active files with byte-for-byte matches in the available stock data. Extras preserve distinct custom variants from the original collection, v1, the Dolphin export, and the later visual fix. The extras folder is a recovery library and stays outside the default installation.

[Bundle.csv](Bundle.csv) and [Extras.csv](Extras.csv) list relative paths, sizes, and SHA-256 hashes. The archives in this payload are for private use. Review redistribution rights before changing the repository visibility.
