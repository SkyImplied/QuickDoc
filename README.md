<div align="center">
  <img src="./logo_dark.png" alt="QuickDoc logo" width="112">
  <h1>QuickDoc</h1>
  <p>Create common files directly from Finder's right-click menu and toolbar.</p>
  <p>
    <a href="https://github.com/SkyImplied/QuickDoc/releases/tag/v1.9.0"><img src="https://img.shields.io/badge/version-v1.9.0-blue" alt="Version v1.9.0"></a>
    <img src="https://img.shields.io/badge/platform-macOS%2026%2B-lightgrey?logo=apple" alt="Platform macOS 26+">
    <img src="https://img.shields.io/badge/built%20with-Swift-F05138?logo=swift&logoColor=white" alt="Built with Swift">
    <a href="https://github.com/SkyImplied/QuickDoc/releases/download/v1.9.0/QuickDoc-1.9.0.dmg"><img src="https://img.shields.io/badge/download-DMG-brightgreen?logo=apple&logoColor=white" alt="Download DMG"></a>
    <a href="https://github.com/SkyImplied/QuickDoc/releases"><img src="https://img.shields.io/github/downloads/SkyImplied/QuickDoc/total?label=downloads" alt="Downloads"></a>
  </p>
  <p>
    English | <a href="README.zh-CN.md">简体中文</a> | <a href="README.zh-TW.md">繁體中文</a> | <a href="README.ja.md">日本語</a>
  </p>
</div>

## Interface

<p align="center">
  <img src="./photos/v1.8.1/en/general.png" alt="QuickDoc General" width="720"><br>
  <strong>General</strong>
</p>

<p align="center">
  <img src="./photos/v1.8.1/en/efficiency.png" alt="QuickDoc Efficiency Tools" width="720"><br>
  <strong>Efficiency Tools</strong>
</p>

<p align="center">
  <img src="./photos/v1.8.1/en/permissions.png" alt="QuickDoc Permissions and Extensions" width="720"><br>
  <strong>Permissions and Extensions</strong>
</p>

<p align="center">
  <img src="./photos/v1.8.1/en/file-types.png" alt="QuickDoc New File Types" width="720"><br>
  <strong>New File Types</strong>
</p>

<p align="center">
  <img src="./photos/v1.8.1/en/finder.png" alt="QuickDoc Finder Actions" width="720"><br>
  <strong>Finder Actions</strong>
</p>

<p align="center">
  <img src="./photos/v1.8.1/en/about.png" alt="QuickDoc About" width="720"><br>
  <strong>About</strong>
</p>

QuickDoc is a macOS utility built around a Finder Sync extension. It adds a practical `New File` submenu to Finder's context menu, and since v1.3 it also supports adding QuickDoc to the Finder toolbar so file creation can be invoked directly from the toolbar.

## What's New in v1.9.0

- Upgraded built-in context menu file types to modern formats (#29): Word (`.docx`) now opens natively in modern Microsoft 365 format (`compatibilityMode="15"`, Aptos Office Theme) without Compatibility Mode; Excel (`.xlsx`) and PowerPoint (`.pptx`) upgraded to Microsoft 365 formats with Aptos theme and all 11 standard slide layouts; CSV, HTML, and RTF updated to UTF-8 BOM RFC 4180, modern HTML5 (`viewport` + dynamic `lang`), and full RTF 1.9.1 headers.
- Improved in-app update reliability with HTML fallback digest parsing when the GitHub API is rate-limited, plus clearer localized rate-limit messages.

## What's New in v1.8.9

- Improved "Open in Terminal": in addition to right-clicking empty space for the current folder, right-clicking a selected folder now opens directly inside it, and right-clicking a file or app bundle opens in its containing folder.

## What's New in v1.8.8

- Added multi-selection path copying: selecting multiple files or folders copies all full paths separated by line breaks at once.
- Improved menu bar display, layout, and quick toggle interactions.

## What's New in v1.8.7

- Added **Show Icons in Context Menu** (General settings) to toggle icons for QuickDoc items in Finder's context menu, synced with menu and experience previews.
- Added **Simplify Menu Names** (New File Types → Menu Order) to show short format names (such as `Word`, `PowerPoint`, `TXT`, `Markdown`) in the `New File` submenu across all four languages and previews.
- Lightweight Finder Sync optimizations: per-menu selection caching, pasteboard URL caching by `changeCount`, precomputed shared paths, skipping unnecessary selection lookups when Quick Actions and Permanent Delete are disabled, and lazy diagnostic log evaluation (`@autoclosure`).

## What's New in v1.8.6

- Added support for adding custom apps to open directories and selected files from Finder's context menu.

## What's New in v1.8.5

- Added Homebrew support (`SkyImplied/homebrew-tap`) for installing, upgrading, and uninstalling QuickDoc.
- Added in-app detection and upgrade guidance when QuickDoc is managed by Homebrew.

## What's New in v1.8.4

- Fixed some minor issues.

## What's New in v1.8.3

- The update check still asks before downloading the GitHub ZIP.
- Confirmation opens a compact update window with a progress bar, the downloaded and total size, and Cancel. The main app stays open during the download.
- The package is checked against the published SHA-256, the identity and version of the app, Finder extension, and login item, and `codesign --verify --deep --strict`.
- QuickDoc replaces itself and reopens only after you click Install and Restart.
- If replacement fails, the previous copy is restored.
- Release builds remain ad-hoc signed. They are not Developer ID signed and they are not notarized. macOS may still say the developer cannot be verified. This check does not bypass Gatekeeper.

## What's New in v1.8.2

- Fixed Follow System treating the region as more important than the writing system. Simplified Chinese identifiers such as `zh-Hans-HK` were recognized as Traditional Chinese.
- Fixed the system `AppleLanguages` list being inherited and treated as a manual language choice when QuickDoc had no language of its own.
- A language already chosen in Settings is kept.

## What's New in v1.8.1

- Added English, Traditional Chinese, and Japanese. Simplified Chinese remains available.
- QuickDoc follows the macOS preferred language, including regional variants. In Settings you can also choose Follow System, 简体中文, 繁體中文, English, or 日本語.
- The settings window and menus use the selected language immediately. The Finder extension uses the same language the next time its menu appears.

## What's New in v1.8.0

- The default settings window is now 960×720, and the minimum window size is 880×660.
- The settings interface is simplified, with a native collapsible sidebar and reorganized pages.
- Added an experimental switch, off by default: “外置硬盘右键菜单（实验性）”. General use is not recommended. Turning it on monitors external-disk mount points, and Finder may show the QuickDoc logo as the disk icon. After turning it off, Finder may keep that icon until it reloads the disk. Leave the switch off and add QuickDoc to the Finder toolbar if the icon matters.
- The switch only offers a contextual menu for a local, browsable volume mounted directly at `/Volumes/<name>` when DiskArbitration reports it as non-internal and using USB, Thunderbolt, PCI Express, SD, FireWire, SATA, SAS, SCSI, or ATAPI. Disk images, network volumes, and simulator volumes are excluded. This is not a promise that every external disk or file system works.

## What's New in v1.7.7

- Fixed the Finder toolbar menu stalling on “Waiting…” while the menu was being built with a synchronous AppleEvent back to Finder.
- Fixed toolbar actions on folders outside the monitored set, including external volumes, so QuickDoc no longer falls back to the home folder. If the destination cannot be determined, the action is cancelled.
- Added the Finder automation entitlement to the main app so macOS can request permission for QuickDoc to control Finder, and log the numeric AppleEvent error when that lookup fails.

## What's New in v1.7.6

- Fixed a bug where mounted external drives, USB drives, and other system volumes could incorrectly display the QuickDoc app icon. QuickDoc on external volumes is now available through the Finder toolbar without injecting a right-click menu.
- Added a clear write warning when an external drive uses a file system that macOS cannot write to or is mounted read-only.

## What's New in v1.7.5

### Bug Fixes

- Fixed a critical safety issue where invoking Copy, Cut, or Permanent Delete from an empty Finder area with nothing selected could incorrectly operate on the current directory or all of its contents.
- Fixed Copy, Cut, and Permanent Delete sometimes doing nothing after a file or folder was explicitly selected.
- Fixed the QuickDoc Dock icon unexpectedly appearing while handling a Permanent Delete request.
- Added strict selection-context validation so high-risk file actions only run against explicitly selected items.

### App Upgrades & Visual Refresh

- Refreshed the entire interface with consistent cards, icons, spacing, and interaction styles.
- Reorganized the sidebar and moved Finder productivity features into a dedicated `Efficiency Tools` page.
- Redesigned General, Efficiency Tools, New File Types, Custom Templates, and Finder menu preview sections.
- Added animated demonstrations for the Finder context menu and QuickDoc menu bar experience.
- Improved the Copy, Paste, and Cut layout and added a clear notice that QuickDoc actions are independent from Finder's built-in clipboard commands.
- Refined terminal selection, path copying, display modes, and software update guidance.
- Improved readability, operation safety, and overall usability.

## What's New in v1.7.1

- The Permissions & Extensions walkthrough card now supports Dark Mode.

## What's New in v1.7.0

- Added Light, Dark, and Follow System appearance modes.
- Added an interactive extension-permission walkthrough card for clearer setup guidance.

## What's New in v1.6.5

- Choose whether to show or hide Copy, Paste, and Cut independently.
- Updated Copy, Paste, and Cut with a unified icon style.
- Added permanent deletion for selected files and folders, with a risk confirmation before deletion.
- Copy, Paste, Cut, and Permanent Delete can be grouped under `快捷操作` or displayed individually in Finder's top-level context menu.

## What's New in v1.6.4

- Quick Actions now support a customizable expanded or collapsed layout.
- In expanded mode, `Copy`, `Paste`, and `Cut` appear directly in Finder's top-level context menu.
- In collapsed mode, the behavior matches earlier versions: the three actions stay grouped inside the top-level `快捷操作` submenu.

## What's New in v1.6.3

- Fixed the display mode option hit area in General settings so clicking anywhere in an option card switches the mode.

## What's New in v1.6.1

- Fixed a bug where `Open in Terminal` could sometimes open the main QuickDoc app window and show its Dock icon.
- Fixed abnormal app logo sizing for some users.

## What's New in v1.6.0

- Fixed copy and cut actions when invoking QuickDoc from the Finder toolbar in cloud drive and external drive folders.
- Added Finder right-click menu support for external drives. Older versions only supported external drive access through the toolbar. Due to Apple platform restrictions, cloud drive folders do not yet support direct right-click invocation; please continue using the toolbar there.
- Improved the DMG installation window with a cleaner drag-to-install layout.

## What's New in v1.5.5

- `Copy Current Path` now follows the current Finder selection: with nothing selected it copies the current folder path, and with a file or folder selected it copies that selected item's full path.
- Split `Open in Terminal` and `Copy Current Path` into separate General settings sections, making terminal selection and path-copy behavior easier to scan.
- Refined the path-copy description in General settings so the folder-vs-selected-item behavior is clear before enabling it.

## What's New in v1.5.4

- Added custom file templates for enabled file types, so Word, Excel, PowerPoint, TXT, and custom extensions can create files from user-provided templates instead of only blank defaults.
- Added a dedicated template manager that separates templates by file type and supports custom display names, visibility toggles, ordering, renaming, and deletion.
- Finder's `New File` menu now expands into a third-level template menu when a file type has visible templates, with `Blank default document` kept as the first option.
- Custom file types now use the unified blank-file icon, and the template manager only shows file types that are enabled in the main new-file settings.

## What's New in v1.5.2

- Fixed several known issues
- Refined the app experience and refreshed the About page with the latest feature overview and contact information
- Improved the DMG installation flow with clearer drag guidance, larger icons, centered content, and sharper Retina installation text

## What's New in v1.5.1

- Fixed an issue where PowerPoint could report newly created `.pptx` files as having problematic content and ask to repair them
- Updated the built-in blank PPTX template with the standard masters, layouts, theme, document properties, and relationships expected by PowerPoint

## What's New in v1.5.0

- Added custom terminal app support for `Open in Terminal`, so users can choose third-party terminals instead of being limited to macOS Terminal
- The General settings page now shows the selected terminal app with its icon, name, and path, plus direct actions to change it or restore the system Terminal
- Refactored the built-in file type icons with a more unified visual style

## What's New in v1.4.1

- Added a `Silent Launch` option beneath `Launch at Login` in General settings
- When enabled, QuickDoc starts in the background after macOS login without opening the main window

## What's New in v1.4.0

- Added a dedicated template menu bar icon with automatic light and dark mode adaptation
- Both left-click and right-click now open the menu bar shortcut menu
- Added menu bar shortcuts for configuring new file types and optional Finder actions without opening the main window
- Secondary menu toggles stay open so multiple settings can be changed in one pass
- Added an in-app update checker that asks for confirmation before downloading a new version, validates the ZIP package, replaces the previous app after quitting, relaunches QuickDoc, and confirms when the upgrade is complete

## What's New in v1.3.1

- Fixed an issue where creating a file on the Desktop could open an unwanted Finder window
- Fixed an issue where `Open in Terminal` could launch an extra terminal window in the home directory
- Thanks to [DD-hit](https://github.com/DD-hit) for contributing these fixes in [#4](https://github.com/SkyImplied/QuickDoc/pull/4)

## What's New in v1.3

- Added a Finder toolbar entry so QuickDoc can be added to Finder's toolbar and invoked directly
- Finder toolbar support works across local Finder folders, external drives, cloud drive folders, and other monitored locations
- Expanded Finder Sync monitoring to user folders, common directories, external volumes, and iCloud Drive, fixing previous external-drive and cloud-drive coverage gaps
- Added a redesigned settings app with pages for `General`, `Permissions & Extensions`, `New File Types`, and `Finder Actions`
- Added four app display modes: menu bar only, hidden in both menu bar and Dock, Dock only, and menu bar + Dock
- Added launch at login, `Open in Terminal`, and `Copy Current Path` toggles
- Added in-app Finder Sync status confirmation with a direct shortcut to system settings
- Added menu preview and ordering controls so the Finder right-click menu stays in sync with your chosen order
- Improved Finder restart flow so extension refresh is more reliable after configuration changes

## Why QuickDoc

- Create common files directly from Finder without opening another app
- Create files from your own templates instead of rebuilding the same document styles by hand
- Show only the file types you actually use
- Add custom extensions for your own workflow
- Keep the context menu organized with visual ordering controls
- Open the current folder in your selected terminal app or copy its path from the same right-click menu
- Copy, paste, or cut Finder items from the optional Quick Actions submenu
- Avoid overwriting files by automatically appending numeric suffixes when names already exist

## Supported File Types

Built-in file types in v1.8.0:

- TXT
- Markdown (`.md`)
- Word (`.docx`)
- Excel (`.xlsx`)
- CSV
- PowerPoint (`.pptx`)
- JSON
- Blank file
- Python (`.py`)
- HTML
- Shell (`.sh`)
- Rich Text (`.rtf`)

Default-enabled types are `TXT`, `Markdown`, `Word`, `Excel`, `CSV`, `PowerPoint`, `JSON`, and `Blank file`.

## How It Works

1. Launch `QuickDoc.app`
2. Open the `Permissions & Extensions` page or use `Open Extension Settings`
3. Enable `QuickDocFinderSync` in macOS Finder Extensions
4. Right-click a folder background, selected folder, or the Desktop in Finder
5. Choose `新建文件` and create the file you want

If enabled in settings, `在终端中打开` and `复制当前路径` will appear in the top-level Finder context menu. Copy, Paste, Cut, and Permanent Delete can be enabled independently, then either grouped under `快捷操作` or expanded into top-level menu items.

`在终端中打开` uses the terminal app selected in General settings. You can choose a third-party terminal app or restore the system Terminal at any time.

## Installation

### Option 1: Install via Homebrew

```bash
brew tap SkyImplied/tap
brew install --cask quickdoc
```

Or install in one command:

```bash
brew install --cask SkyImplied/tap/quickdoc
```

> On Homebrew 7+, Homebrew may prompt you to trust a third-party tap first (`brew trust skyimplied/tap`).

Common Homebrew commands:

```bash
# Upgrade (also upgraded automatically by `brew upgrade`)
brew upgrade --cask quickdoc

# Uninstall
brew uninstall --cask quickdoc

# Uninstall and remove local settings and extension data
brew uninstall --cask --zap quickdoc
```

### Option 2: Download the DMG

Download the latest `QuickDoc-<version>.dmg` from GitHub Releases, open it, and drag `QuickDoc.app` into `Applications`.

After installing:

1. Open `QuickDoc.app`
2. Go to `权限与扩展` or click `打开扩展设置`
3. Enable `QuickDocFinderSync` in `System Settings > Privacy & Security > Login Items & Extensions`
4. If the menu does not appear right away, use QuickDoc's `立即重启 Finder` action

After installing v1.4.0 or later, future versions can be checked from the `检查更新` button at the bottom of the General page. QuickDoc asks for confirmation before downloading. Starting with v1.8.3, confirmation opens a compact update window. It shows progress, the downloaded and total size, and Cancel, and the main app stays open. After the published SHA-256, bundle identity, version, and code signature are checked, QuickDoc waits. It replaces itself and reopens only when you click Install and Restart. If replacement fails, the previous copy is restored. A copy already installed from a version before v1.8.3 still replaces itself immediately after confirmation, because that step is part of the older app.

If macOS warns that the app is from an unidentified developer, open it once from Finder with `Control` + click and choose `Open`. Release builds are ad-hoc signed. They are not Developer ID signed and they are not notarized.

## Build From Source

QuickDoc requires full Xcode because Finder Sync extensions cannot be built with Command Line Tools alone.

### Option 1: build and run locally with one command

```bash
sudo xcode-select -s /Applications/Xcode.app/Contents/Developer
./script/build_and_run.sh
```

This script will:

1. Build the `QuickDoc` app and Finder extension
2. Refresh Finder extension registration
3. Restart Finder
4. Launch `QuickDoc.app`

After the first launch, enable `QuickDocFinderSync` manually if macOS has not enabled it yet.

### Option 2: build manually in Xcode

1. Run this once if needed:

```bash
sudo xcode-select -s /Applications/Xcode.app/Contents/Developer
```

2. Open `QuickDoc.xcodeproj` in Xcode
3. Select the `QuickDoc` scheme
4. Click `Run`
5. Enable `QuickDocFinderSync` in Finder Extensions

## Build Release Artifacts

To package your own `.app`, `.zip`, or `.dmg` from source:

```bash
./script/package_release.sh
```

Artifacts will be generated in `build/release/`.

## Troubleshooting

If Finder does not refresh after changing settings or rebuilding, restart Finder:

```bash
killall Finder
```

If a menu click does nothing, stream app and extension logs while testing:

```bash
log stream --info --style compact --predicate 'process == "QuickDoc" OR process == "QuickDocFinderSync"'
```
