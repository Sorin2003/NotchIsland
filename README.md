# NotchIsland

NotchIsland turns the MacBook notch into a small media player. It shows what is playing in Apple Music, Spotify or your browser, and lets you control it without leaving the app you are in.

**[Website and download](https://eightyit.ro/notchisland/)**

![The island expanded, showing a demo track with artwork, a progress bar and playback buttons](docs/images/expanded.png)

While something plays, the island stays small: artwork on the left of the notch, moving bars on the right.

![The island in its compact form around the notch](docs/images/compact.png)

## Using it

- **Hover** over the notch to open the island.
- **Click** the island to pin it open. Press Esc or click elsewhere to unpin it.
- **Click the artwork** to jump to the app or browser tab that is playing.
- **Drag the progress bar** to seek.
- The **menu bar icon** has launch at login, a demo track and quit.

## What works where

| Source | Title and artwork | Play / pause | Previous / next | Seek |
|---|---|---|---|---|
| Apple Music, Spotify | Yes | Yes | Yes | Yes |
| Safari, Chrome, Brave, Edge with JavaScript access | Yes | Yes | Next works on YouTube only; previous restarts the video | Yes |
| The same browsers without JavaScript access | Title on known sites, artwork on YouTube | Media keys | Media keys | No |
| Opera | Title on known sites, artwork on YouTube | Media keys | Media keys | No |

Known sites are YouTube, Vimeo, Twitch, Netflix and SoundCloud. Other sites appear when their tab is active and playing.

Opera removed the scripting command that JavaScript access needs, so it cannot be turned on there.

## Requirements

- macOS 15 or later
- A Mac with a built-in display. The island is designed for the notch; without one it stays hidden until media plays or you point at the top centre of the screen.
- Apple silicon for the ready-made installer

## Install

1. Download `NotchIsland-1.0.1.dmg` from the [`Installer`](Installer) folder, open it and drag NotchIsland to Applications. There is also a `.pkg` that installs it for you.
2. Open NotchIsland. macOS will refuse the first time, because the app is not notarized by Apple. Click **Done**, not Move to Trash.
3. Go to **System Settings › Privacy & Security**, scroll down to NotchIsland, click **Open Anyway** and confirm. You do this once for each version you download.

NotchIsland has no Dock icon: look for it in the menu bar and at the notch. The disk image window shows these steps too. If you use the `.pkg`, macOS blocks the package instead of the app, and you allow it the same way.

If you would rather not run an app that Apple has not checked, build it from source instead.

### Permissions

macOS asks for these as they are needed:

- **Automation**, once for each player and browser, to read what is playing and control it.
- **Accessibility**, to send the play, next and previous media keys. It is only needed for browsers without JavaScript access.

The installer is not signed with a Developer ID, so macOS may ask for these permissions again after an update.

### Optional: the progress bar for browser video

Seeking in a browser needs JavaScript access:

- **Safari:** Settings › Advanced › Show features for web developers, then Develop › Allow JavaScript from Apple Events
- **Chrome, Brave, Edge:** View › Developer › Allow JavaScript from Apple Events

Think before turning this on. It lets every app that you have allowed to control the browser run code in your open pages, not only NotchIsland.

## Privacy

NotchIsland has no analytics and no server of its own.

- About every two seconds it reads the address and title of the open tabs in each supported browser that is running. With JavaScript access, it also looks for audio and video in each page. This stays on your Mac.
- It downloads artwork from the address given by the player or page. For YouTube videos it also asks YouTube for the title and channel, which sends YouTube the video's ID.

## Build from source

You need Xcode 26 or later (Swift 6.2).

```bash
swift test                   # run the tests
Scripts/bundle_app.sh        # build build/NotchIsland.app
Scripts/make_installer.sh    # build the .dmg and .pkg in Installer/
Scripts/make_dmg_background.sh   # redraw the steps shown in the .dmg window
```

`bundle_app.sh` uses your Apple Development certificate if you have one, so macOS keeps the permissions between builds. `make_installer.sh` signs without an identity, so your email address does not end up in the file. Set `SIGN_IDENTITY` to choose a certificate for either script.

To try the interface without playing anything, quit NotchIsland and start it with a demo track:

```bash
NOTCH_DEMO=1 NOTCH_PIN=1 build/NotchIsland.app/Contents/MacOS/NotchIsland
```

### How the code is organised

| Folder | Contents |
|---|---|
| `Sources/NotchIslandKit/Models` | Track, geometry and island state |
| `Sources/NotchIslandKit/Services` | Reading and controlling the players and browsers |
| `Sources/NotchIslandKit/Views` | The SwiftUI interface |
| `Sources/NotchIslandKit/Window` | The window around the notch, hover and clicks |
| `Tests` | Unit tests, including the generated AppleScript |

## Known limitations

- Firefox, Arc and other browsers are not supported.
- Brave and Edge use the same code as Chrome but have not been tested.
- Media keys go to whichever app macOS considers the current player, which may not be the one in the island.
- The island appears only on the built-in display.

## Contributing

Bug reports and pull requests are welcome. For a bug, please include your macOS version, the player or browser, and whether JavaScript access is on. Run `swift test` before opening a pull request.

## License

NotchIsland is free for noncommercial use under the [PolyForm Noncommercial License 1.0.0](LICENSE). You may use it, read and change the code, and share it for free. You may not sell it, or a modified version of it.

Copies obtained under the MIT license, up to 28 December 2026, keep that license.

NotchIsland is not affiliated with Apple, Spotify, Google or any other company mentioned here.
