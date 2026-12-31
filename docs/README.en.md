<p align="center"><img src="icon.png" width="88" height="88" alt="ShouYiShou icon"></p>

# ShouYiShou · 收一收

Hide the Mac menu bar icons you rarely use. Hover over the four-square button to bring them back into view, then move away to dismiss the panel.

[Download v2.1.1 for Apple silicon](https://github.com/tzrj0/ShouYiShou/releases/download/v2.1.1/ShouYiShou-2.1.1-macOS-arm64.zip) · [All releases](https://github.com/tzrj0/ShouYiShou/releases) · [中文](../README.md)

<p align="center">
  <a href="https://github.com/tzrj0/ShouYiShou/releases/download/v2.1.1/ShouYiShou-demo.mp4">
    <picture>
      <source media="(prefers-reduced-motion: reduce)" srcset="hover-original.png">
      <img src="demo.webp" width="820" alt="Click the eye to hide Claude, hover to reveal the hidden icons, move away to dismiss, then right-click to restore Claude.">
    </picture>
  </a>
  <br><sub>15-second animated demo in Chinese · <a href="https://github.com/tzrj0/ShouYiShou/releases/download/v2.1.1/ShouYiShou-demo.mp4">Download MP4 (1080p, 60 fps, 3.8 MB)</a></sub>
</p>

## Get started

The app has a Simplified Chinese interface and targets macOS Tahoe 26. The Apple silicon build was tested on macOS 26.5.1. It is ad hoc signed and has not been notarized by Apple. macOS may block it on first launch. You can also build from source.

1. Unzip the archive, move **收一收.app** to Applications and open it.
2. Click the eye next to an app to hide its icon. New apps keep their existing macOS settings.
3. Hover over the four-square button to view hidden icons. Click an icon to open its app. Right-click and select **恢复到菜单栏** to restore it.
4. Click the four-square button to manage apps. Use ⌘F to search or select **固定图标栏** for a persistent, draggable strip.

<p align="center"><img src="macos-overview.png" width="730" alt="The menu bar overview on macOS Tahoe with twelve apps and eight hidden icons"></p>

<p align="center"><img src="hover-original.png" width="664" alt="The hover panel on macOS Tahoe with eight hidden app icons and names"></p>

## Permissions and settings

Hiding and restoring icons and using the hover panel work without granting Accessibility or Screen Recording. The app runs locally with no network requests. Accessibility helps identify overflow and open the original menus when supported. Screen Recording allows snapshots of individual menu bar icons. Badges can be stale. Without a snapshot the app uses the application icon.

The app changes the menu bar preferences stored by macOS 26. The format can change in a future OS update. The app stops writing when it encounters an unsupported format. Some apps share a single switch with their helpers.

**Hidden icons stay hidden after you quit.** To undo changes before uninstalling, click **恢复我隐藏的图标** or adjust individual apps in System Settings → Menu Bar.

## Build

Use Xcode Command Line Tools with the macOS 26 SDK. The script targets the architecture of the build machine.

```sh
git clone https://github.com/tzrj0/ShouYiShou.git
cd ShouYiShou
./build.sh
open build/收一收.app
```

To check layout, hover timing and preference parsing, run the test build with a separate bundle identifier.

```sh
./build.sh build --check
build/MenuFoldCheck.app/Contents/MacOS/MenuFold --preview-test
```
