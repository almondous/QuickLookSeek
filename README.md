# QuickLookSeek

[日本語](README.ja.md)

**Watching a video in macOS Quick Look? Tap → to skip ahead 15 seconds or ← to go back 15 seconds.**

The arrow keys work even when the playback controls are hidden. Press **C** to capture the current frame and save it as a PNG in the same folder as the video.

QuickLookSeek lives in the menu bar. It uses Finder’s own preview and has no third-party dependencies.

## Keyboard shortcuts

| Key | Action |
| --- | --- |
| ← | Skip back 15 seconds |
| → | Skip forward 15 seconds |
| ← ← (within 0.3 seconds) | Skip back 60 seconds total |
| → → (within 0.3 seconds) | Skip forward 60 seconds total |
| Shift + ← | Jump halfway from here to the start |
| Shift + → | Jump halfway from here to the end |
| C | Save the current frame as a PNG |

The first tap moves immediately. A second tap in the same direction adds 45 seconds. ↑ and ↓ stay available for file selection.

### Zeno Seek

Hold Shift and tap an arrow to cover half the distance to that end of the video. Each tap makes a smaller jump, which is handy for finding a scene near the credits.

On a 10-minute video, starting at 5:00 each time, try either direction.

```text
Shift + →    5:00  →  7:30  →  8:45  →  9:22.5
Shift + ←    5:00  →  2:30  →  1:15  →  0:37.5
```

## System requirements and installation

[Download QuickLookSeek v1.0.0](https://github.com/almondous/QuickLookSeek/releases/download/v1.0.0/QuickLookSeek.zip), unzip it, move the app to Applications and open it. No developer tools are needed. Continue to [First launch](#first-launch).

| Requirement | v1.0.0 release |
| --- | --- |
| macOS | Deployment target 13.0. Compatibility across all later versions is unverified. |
| CPU | Universal 2 with Apple Silicon (`arm64`) and Intel (`x86_64`) |
| Tested on | Apple M4 Pro running macOS 27.2.1 (26B131). Launch and self-tests passed after extraction. Intel execution is unverified. |
| Permission | Accessibility access to control Quick Look in Finder |
| Video | Playable in Finder’s Quick Look. PNG capture also requires an AVFoundation-readable source and a writable destination folder. |

The release is ad-hoc signed and has not been notarized by Apple. If macOS blocks launch, see [Apple’s guidance](https://support.apple.com/en-us/102445).

## Building from source

### v1.0.0 build environment

| Component | Version or setting |
| --- | --- |
| Host | Apple M4 Pro running macOS 27.2.1 (26B131) |
| Developer tools | Xcode Command Line Tools 27.2 (27.2.0.0.1792721180) |
| SDK | macOS 27.2 (26B118) |
| Compiler | Apple Swift 6.4.2 in Swift 5 language mode with optimization (`-swift-version 5 -O`) |
| Release packaging | Compiled separately for `arm64-apple-macos13.0` and `x86_64-apple-macos13.0`, combined with `lipo` and signed with `codesign` |

The standard `./build.sh` builds for the host architecture and uses the compiler’s default deployment target. On the host above, these were arm64 and macOS 27.2. Install Command Line Tools with `xcode-select --install` if needed.

```sh
git clone https://github.com/almondous/QuickLookSeek.git
cd QuickLookSeek
./build.sh
open build/QuickLookSeek.app
```

The script compiles Swift, signs the app locally, verifies the signature and runs tests for seek calculations and double taps. These tests do not drive Finder.

## First launch

1. In **System Settings → Privacy & Security**, open **Accessibility** or **Device Control and Data Access**. Add the built app with **+** and enable it. If you prefer Applications, move the app there before granting access and launch that copy.
2. While previewing a video in Finder, tap **→** to skip ahead 15 seconds.

Look for **←15→** in the menu bar to see when QuickLookSeek is ready. Use ↑ or ↓ to switch videos, then keep seeking with the left and right arrows. The menu messages are in Japanese.

## Capture and troubleshooting

- **PNG ✓** means a frame was saved, for example `movie_00-01-00.png`. Repeated captures add `_2`, `_3`, and so on. **PNG !** means capture failed. Click the menu bar item for details.
- Capture reads the video with AVFoundation, so playback controls and the pointer stay out of the image. Finder must expose the source file and its folder must be writable. Timeline rounding can affect frame accuracy.
- If the controls are hidden, the pointer may briefly move to reveal them. QuickLookSeek tries to restore it if you haven't moved it yourself.
- Detection depends on the Quick Look controls exposed by macOS. Some previews may not work. If the app stays idle, check the permission, especially after moving or rebuilding the app.

## Privacy and removal

Accessibility grants broad control over other apps. QuickLookSeek uses it to inspect Finder’s selection and operate Quick Look. It registers shortcuts while it detects a matching preview in the foreground. It makes no network requests. PNGs saved in synced folders may sync through your file provider.

To uninstall, choose **QuickLookSeekを終了** in the menu, remove the permission and delete the app.

## Why “Zeno Seek”?

In [Zeno’s Achilles and the Tortoise](https://plato.stanford.edu/entries/paradox-zeno/), the tortoise gets a head start. Whenever Achilles reaches the spot the tortoise just occupied, it has already moved ahead. How can he ever catch it?

Here Achilles (A) runs twice as fast as the tortoise (T). Read each row as a snapshot of the same track.

```text
A---------------T                 gap 16
                A-------T         gap  8
                        A---T     gap  4
                            A-T   gap  2
                              AT  gap  1
```

The shrinking gap inspired the name. With Shift + →, the gap is the time left to play.
