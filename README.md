# NotchIsland

NotchIsland turns the MacBook notch into a small media player. It shows what is playing in Apple Music, Spotify, your browser or any other app, and lets you control it without leaving the app you are in.

**[Website and download](https://eightyit.ro/notchisland/)**

![The island expanded, showing a demo track with artwork, a progress bar and playback buttons](docs/images/expanded.png)

While something plays, the island stays small: artwork on the left of the notch, moving bars on the right.

![The island in its compact form around the notch](docs/images/compact.png)

## Using it

- **Hover** over the notch to open the island.
- **Click** the island to pin it open. Press Esc or click elsewhere to unpin it.
- **Click the artwork** to jump to the app or browser tab that is playing.
- **Drag the progress bar** to seek.
- **See your calendar:** turn on **Calendar** in the settings, then click the arrow on the right of the island or swipe left with two fingers. Swipe right to go back.
- **Click the gear** for the settings: open at login, the calendar, which app opens when nothing is playing, updates and quit. NotchIsland has no Dock or menu bar icon, so everything is here.

![The settings popup below the open island](docs/images/settings.png)

### Calendar

The calendar page shows a month and the events of the day you pick. Today opens at what is still to come. Click an event to open the Calendar app.

![The calendar page: a month on the left, the events of the day on the right](docs/images/calendar.png)

It shows the calendars that are in Apple's Calendar app, including Google, Exchange and other accounts you added to macOS. Invitations you declined are left out. NotchIsland only reads events and never adds or changes them.

## What it can show

The island shows what macOS shows under Now Playing in Control Center: title, artist, artwork and position. That covers Apple Music, Spotify, video and music in a browser, and other apps that tell macOS what they play. When several things play, macOS decides which one is current.

Play, pause, skip and seek go to that player, and work wherever it accepts them. Many sites have no previous or next.

Clicking the artwork opens the app. In Safari, Chrome, Opera, Brave and Edge it also switches to the tab that is playing.

## Requirements

- macOS 15 or later
- A Mac with a built-in display. The island is designed for the notch; without one it stays hidden until media plays or you point at the top centre of the screen.
- Apple silicon for the ready-made installer

## Install

1. Download `NotchIsland-1.2.0.dmg` from the [`Installer`](Installer) folder, open it and drag NotchIsland to Applications. There is also a `.pkg` that installs it for you.
2. Open NotchIsland. macOS will refuse the first time, because the app is not notarized by Apple. Click **Done**, not Move to Trash.
3. Go to **System Settings › Privacy & Security**, scroll down to NotchIsland, click **Open Anyway** and confirm. You do this once for each version you download.

With [Homebrew](https://brew.sh), this replaces step 1:

```bash
brew install --cask sorin2003/tap/notchisland
```

NotchIsland has no icon in the Dock or menu bar: point at the notch to open it. The disk image window shows these steps too. If you use the `.pkg`, macOS blocks the package instead of the app, and you allow it the same way.

If you would rather not run an app that Apple has not checked, build it from source instead.

### Updates

When there is a new version, a dot appears on the gear and the settings offer an **Update** button. It downloads the new version, checks that it is signed with the same certificate as the one you have, replaces the app and opens it again. You do not need Open Anyway for these updates.

If you installed NotchIsland with the `.pkg`, macOS does not let it replace itself, so the settings send you to the download page instead.

Versions before 1.0.2 do not check for updates. Download the newest version once by hand, and give it the permissions below again.

### Permissions

macOS asks for these as they are needed:

- **Automation**, when you click the artwork of something playing in a browser, so NotchIsland can find its tab, and when play opens Apple Music or Spotify for you, so it can start the music. Showing and controlling what plays needs no permission.
- **Calendars**, only if you turn on the calendar page. Choose full access: macOS has no permission for reading events alone.

From 1.0.2 on, every version is signed with the same certificate, so macOS should keep these permissions when you update.

Versions before 1.0.4 also asked for **Accessibility**, which macOS 27 calls overriding system protections. NotchIsland no longer uses it, so you can remove it from that list in System Settings › Privacy & Security.

Versions before 1.2.0 needed JavaScript access in the browser for the progress bar. If you turned on **Allow JavaScript from Apple Events** only for NotchIsland, turn it off again: it lets every app that you have allowed to control the browser run code in your open pages.

## Privacy

NotchIsland has no analytics and no server of its own.

- It asks macOS what is playing. This stays on your Mac.
- When you click the artwork of something playing in a browser, it reads the addresses and titles of the open tabs to find the right one. This stays on your Mac too.
- With the calendar page on, it reads your events to show them. They stay on your Mac.
- Once a day, and when you open the settings, it asks GitHub which version is the newest. GitHub sees your IP address, as it does with any download.

## Build from source

You need Xcode 26 or later (Swift 6.2).

```bash
swift test                   # run the tests
Scripts/bundle_app.sh        # build build/NotchIsland.app
Scripts/make_installer.sh    # build the .dmg and .pkg in Installer/
Scripts/make_dmg_background.sh   # redraw the steps shown in the .dmg window
```

Published versions are signed with a self-signed certificate named "NotchIsland". Both scripts use it when it is in the keychain. Without it, `bundle_app.sh` uses your Apple Development certificate if you have one, so macOS keeps the permissions between builds, and `make_installer.sh` signs without an identity, so your email address does not end up in the file. Set `SIGN_IDENTITY` to choose a certificate for either script.

Installed copies accept only updates signed with the certificate they are signed with, so your own build does not update itself to the published version.

To try the interface without playing anything, quit NotchIsland and start it with a demo track:

```bash
NOTCH_DEMO=1 NOTCH_PIN=1 build/NotchIsland.app/Contents/MacOS/NotchIsland
```

To try an update without publishing it, set `NOTCH_UPDATE_FEED` to the address of a file in the format of GitHub's latest release.

### How the code is organised

| Folder | Contents |
|---|---|
| `Sources/NotchIslandKit/Models` | Track, calendar, geometry and island state |
| `Sources/NotchIslandKit/Services` | Reading and controlling what plays, reading the calendar, updates, login item |
| `Sources/NotchIslandKit/Views` | The SwiftUI interface |
| `Sources/NotchIslandKit/Window` | The window around the notch, hover and clicks |
| `Tests` | Unit tests, including the generated AppleScript |

## Known limitations

- macOS lets only Apple's own programs read what is playing, so NotchIsland reads it with a small script in `osascript`, which comes with macOS. Neither this nor the controls (MediaRemote) are documented by Apple, so a later macOS version could stop them from working.
- If macOS refuses, NotchIsland asks Apple Music, Spotify and the open browser tabs itself, as it did before 1.2.0. That needs Automation for each of them, reads the tabs every two seconds, gets artwork and titles for YouTube videos from YouTube, and shows less.
- Firefox, Arc, Brave and Edge have not been tested.
- Safari ignores the controls for a video that started by itself, until you press play on the page once.
- The island appears only on the built-in display.
- The calendar page also shows calendars that are unticked in the Calendar app, because macOS does not tell other apps which ones are hidden.

## Contributing

Bug reports and pull requests are welcome. For a bug, please include your macOS version, and the player or browser. Run `swift test` before opening a pull request.

## License

NotchIsland is free for noncommercial use under the [PolyForm Noncommercial License 1.0.0](LICENSE). You may use it, read and change the code, and share it for free. You may not sell it, or a modified version of it.

Copies obtained under the MIT license, up to 28 December 2026, keep that license.

NotchIsland is not affiliated with Apple, Spotify, Google or any other company mentioned here.
