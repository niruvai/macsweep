# MacSweep

A free, open-source Mac cleaner in the spirit of CleanMyMac.

- **Smart Scan**: finds user caches, logs, Xcode/npm/Gradle junk, old installers, incomplete downloads and Trash, and cleans them in one click. Caches of apps that are open are left alone.
- **Space Lens**: shows which folders take the most space, with size bars; open any folder and drill down.
- **Large & Old Files**: finds big files and highlights ones not opened in 6+ months.
- **Duplicates**: finds identical copies of the same file (checked by content, not by name) and keeps the oldest.
- **Uninstaller**: removes an app together with its leftover files in ~/Library.
- **App Leftovers**: finds settings and data left behind by apps you already deleted.
- **Optimization**: free up RAM, flush DNS, reindex Spotlight, rebuild Launch Services, thin Time Machine snapshots, run maintenance scripts; see the apps using the most memory; review launch agents and background items.
- **Menu bar monitor**: CPU, memory and storage at a glance, with a Free Up RAM button.

Memory numbers match Activity Monitor ("Memory Used") and storage matches Finder.

Requires macOS 13 or later on Apple Silicon.

## Install

```bash
curl -fsSL https://raw.githubusercontent.com/niruvai/macsweep/main/scripts/install.sh | bash
```

MacSweep keeps itself up to date from GitHub Releases (you can turn this off with the gear button at the bottom of the sidebar).

## Build from source

```bash
./build.sh
```

For the best results, give MacSweep **Full Disk Access** in System Settings → Privacy & Security.

## License

Free to use, change and share. Selling it, or a copy of it, is not allowed without the author's permission. See LICENSE.
