<p align="center">
  <img src="docs/icon-256.png" width="140" alt="MacSweep icon">
</p>

<h1 align="center">MacSweep</h1>

<p align="center">
  A free, honest <b>Mac cleaner</b>, in the spirit of CleanMyMac.<br>
  Clear junk, see what fills your disk, find big and duplicate files, remove apps completely and keep your Mac fast.<br>
  <a href="https://www.nirobislam.com/macsweep"><b>Website</b></a> · <a href="https://github.com/niruvai/macsweep/releases/latest/download/MacSweep.zip"><b>Download</b></a> · <a href="https://www.nirobislam.com/bn/macsweep">বাংলা</a>
</p>

<p align="center">
  <img src="docs/hero.webp" alt="MacSweep Smart Scan with storage, memory and CPU rings and junk categories" width="900">
</p>

<p align="center">
  <a href="https://github.com/niruvai/macsweep/releases/latest"><img src="https://img.shields.io/github/v/release/niruvai/macsweep?label=download&color=2973fa" alt="Latest release"></a>
  <a href="https://github.com/niruvai/macsweep/releases"><img src="https://img.shields.io/github/downloads/niruvai/macsweep/total?color=21d4bf" alt="Downloads"></a>
  <img src="https://img.shields.io/badge/macOS-13%2B-blue" alt="macOS 13+">
  <img src="https://img.shields.io/badge/Apple%20Silicon%20%2B%20Intel-universal-8b5cf6" alt="Universal">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-free%20to%20use%2C%20no%20selling-f472b6" alt="Free to use, no selling"></a>
</p>

---

Mac cleaners usually cost a yearly subscription. MacSweep does the everyday jobs for free, shows you exactly what it will remove, and moves your own files to the Trash so nothing is lost by mistake.

## ✨ Features

### ✨ Smart Scan
- One click finds **user caches, logs, Xcode / npm / Gradle junk, old installers, incomplete downloads and the Trash**
- Every category opens to show its files; tick or untick anything
- **Caches of apps that are open right now are left alone**, so nothing is pulled out from under Photoshop, Premiere or your browser
- Tool downloads that look like caches but aren't (for example Playwright browsers) are skipped
- Asks once before cleaning. Caches and logs are deleted (apps rebuild them); installers and downloads go to the Trash
- Live **Storage, Memory and CPU** rings. Memory matches Activity Monitor's "Memory Used", storage matches Finder

### 🔵 Space Lens
<img src="docs/lens.webp" alt="Space Lens showing folders by size with bars" width="720">

- See which folders take the most space, with size bars, and open any folder to drill down
- Jump to your Home folder, Applications, Library or the whole disk
- Important folders (Library, Documents, Desktop, Downloads, system folders) are **locked** and can't be thrown away from here

### 📄 Large & Old Files
- Finds big files in your home folder (50 MB, 100 MB, 500 MB or 1 GB and up)
- Highlights files you haven't opened in **6 months or more**
- Nothing is ticked until you choose; chosen files go to the Trash

### 🗂 Duplicates
<img src="docs/duplicates.webp" alt="Duplicates grouped by file, oldest copy kept" width="720">

- Finds identical copies of the same file by **content**, not by name
- Keeps the oldest copy in each group and ticks the rest
- Copies go to the Trash, so you can always get them back

### 🧹 Uninstaller
<img src="docs/uninstaller.webp" alt="Uninstaller with an app's leftover files" width="720">

- Removes an app **together with** its caches, preferences, saved state, containers and other leftovers in `~/Library`
- Quits the app first and asks before removing; everything goes to the Trash

### 📁 App Leftovers
- Finds settings and data left behind by apps you **already deleted**
- Nothing is ticked until you check it

### ⚡️ Optimization
<img src="docs/optimize.webp" alt="Maintenance tasks and the apps using the most memory" width="720">

- **Free Up RAM**, **Flush DNS Cache**, **Reindex Spotlight**, **Rebuild Launch Services**, **Thin Time Machine Snapshots**, **Run Maintenance Scripts**
- See the apps using the most memory and quit them with one click
- Review **launch agents and background items** that start on their own

### 📊 Menu bar monitor
- CPU, memory and storage at a glance from the menu bar, with a Free Up RAM button

### 🔄 Auto-update
- MacSweep checks GitHub Releases and updates itself (turn it off with the gear button at the bottom of the sidebar)

## 🛡 What MacSweep never does

- It never touches your documents, photos, videos or projects unless **you** pick them, and then they go to the **Trash**
- It never deletes caches of apps that are open
- It never collects or sends anything. The only network request is the update check to GitHub

## 📦 Install

**One line in Terminal:**

```bash
curl -fsSL https://raw.githubusercontent.com/niruvai/macsweep/main/scripts/install.sh | bash
```

**Homebrew:**

```bash
brew tap niruvai/tap && brew trust niruvai/tap && brew install --cask macsweep
```

**Or manually:** download [MacSweep.zip](https://github.com/niruvai/macsweep/releases/latest/download/MacSweep.zip), unzip, and move **MacSweep.app** to Applications.

### "Apple could not verify MacSweep…"

MacSweep is free and isn't notarized by Apple (that needs a paid Apple developer account), so the first time you open a downloaded copy, macOS shows **"MacSweep" Not Opened**. The app is safe; you only need to allow it once:

1. In that message, click **Done** (not *Move to Trash*).
2. Make sure **MacSweep.app** is in your **Applications** folder.
3. Open **System Settings › Privacy & Security** and scroll down to **Security**.
4. Next to *"MacSweep" was blocked…*, click **Open Anyway** and enter your Mac password.
5. Open MacSweep again and click **Open**.

**Faster:** run this once in Terminal instead, then open MacSweep normally:

```bash
xattr -dr com.apple.quarantine /Applications/MacSweep.app
```

The one-line Terminal install above doesn't show this message at all. Later updates install themselves.

### Full Disk Access (recommended)

To clean everything (the Trash, app containers and some caches), give MacSweep **Full Disk Access**: click **Full Disk Access** at the bottom of the sidebar, or open **System Settings › Privacy & Security › Full Disk Access** and turn MacSweep on.

Works on any Mac with macOS 13 Ventura or later, Apple silicon or Intel.

## 🛠 Build from source

```bash
git clone https://github.com/niruvai/macsweep.git
cd macsweep
./build.sh                    # builds and installs to /Applications
./scripts/build.sh            # only builds build/MacSweep.app and dist/MacSweep.zip
```

Needs only the Command Line Tools (`xcode-select --install`); full Xcode isn't required.

## 🚀 Releasing

Bump `CFBundleShortVersionString` in `Info.plist` and push to `main`.
GitHub Actions builds a universal app and publishes the release. Everyone's MacSweep updates itself within a few hours.

## 🤝 Contributing

Ideas, bug reports and pull requests are welcome. Open an [issue](https://github.com/niruvai/macsweep/issues) to start.

## License

Free to use, change and share. **Not for sale**: you may not sell MacSweep or anything built mainly on it without the author's permission. See [LICENSE](LICENSE) (MIT + Commons Clause).

## About the author

MacSweep is made by **Nirob Islam** (Md. Nurunnabi Islam Nirob) in Bogura, Bangladesh.
[Website](https://www.nirobislam.com) · [Email](mailto:nirob@nirobislam.com) · [Facebook](https://www.facebook.com/mdnurunnabiislamniroob) · [YouTube](https://www.youtube.com/@mdnurunnabiislamnirob) · [Instagram](https://www.instagram.com/niru_bhai_0) · [LinkedIn](https://www.linkedin.com/in/md-nurunnabi-islam-nirob-941848213) · [X](https://x.com/nirob_islambd) · [TikTok](https://www.tiktok.com/@niru.vai)
