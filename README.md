<img src="website/public/media/app-icon.png" width="72" alt="" align="left">

# SpotMenu

Spotifast, Spotify, Apple Music and Cider in your Mac’s menu bar.

[**Download**](https://github.com/kmikiy/SpotMenu/releases/latest/download/SpotMenu.app.zip) · [Website](https://kmikiy.github.io/SpotMenu/) · [What’s new](https://github.com/kmikiy/SpotMenu/releases/latest) · [Donate](https://paypal.me/kmikiy)

![SpotMenu’s popover with Liquid Glass controls, and its Live Activity](website/public/media/readme.webp)

SpotMenu shows what’s playing and lets you skip, like, seek and change the volume without switching windows. It’s a native app, written in Swift and SwiftUI.

## Install

Download [SpotMenu.app.zip](https://github.com/kmikiy/SpotMenu/releases/latest/download/SpotMenu.app.zip), unzip it, and move SpotMenu to your Applications folder. Or use Homebrew:

```sh
brew install --cask spotmenu
```

SpotMenu is signed and notarized by Apple, and keeps itself up to date. It needs macOS 13 or later. The Liquid Glass design needs macOS 26, and the Live Activity needs macOS 27.3.

## What it does

| Popover | Live Activity |
| :---: | :---: |
| <img src="website/public/media/popover-demo.webp" width="300" alt="Skipping songs, liking one and changing the volume in the popover"> | <img src="website/public/media/live-demo.webp" width="420" alt="Opening the Live Activity from the menu bar and skipping songs"> |
| Opens from the song in the menu bar | Comes and goes with your music |

- **Two designs for the popover.** Liquid Glass, with controls you can drag to the top, middle or bottom, or the original one.
- **A menu bar item that fits.** Show the title, the artist or both, in one line or two, with the width you choose.
- **Keyboard shortcuts** for playing, skipping and liking, in every app.
- **Likes** that go straight to your Spotify library. They need [a short setup](#liking-songs).
- **Podcasts and audiobooks** with their episodes and chapters.
- **Album art for local files** in Spotify.

## Using it

| To do this | Do that |
| --- | --- |
| Open the player | Click SpotMenu in the menu bar |
| Show the controls | Move the pointer over the cover |
| Mute | Click the speaker twice |
| Open the settings | Click the gear, or open SpotMenu again from Applications |

## Liking songs

Spotify only lets an app like songs for you if you register it. It takes a few minutes, once:

1. Log in to the [Spotify developer dashboard](https://developer.spotify.com/dashboard) and create an app. Any name will do.
2. Add this redirect URI to it:
   ```
   com.github.kmikiy.spotmenu://callback
   ```
3. Save, and copy the app’s **Client ID**.
4. In SpotMenu’s settings, go to **Player** and turn on **Enable Track Liking**.
5. Paste the Client ID and log in to Spotify.

## Building it

You need Xcode 27.3 or later.

```sh
git clone https://github.com/kmikiy/SpotMenu.git
cd SpotMenu
open SpotMenu.xcodeproj
```

The website is in [`website`](website) and uses [Astro](https://astro.build). Run `npm install` and `npm run dev` there.

Found a bug, or missing something? [Open an issue](https://github.com/kmikiy/SpotMenu/issues). Pull requests are welcome.

For command-line builds, use the repository scripts:

```sh
./scripts/build.sh
./scripts/run.sh
./scripts/test.sh
./scripts/lint.sh
./scripts/format.sh --check
./scripts/validate.sh
```

The scripts use a local Apple Development certificate and detect its development team.
Set `SPOTMENU_SIGN_IDENTITY` and `SPOTMENU_DEVELOPMENT_TEAM` to select another signing identity.
The built app is at `build/Build/Products/Debug/SpotMenu.app` inside this checkout.
Set `SPOTMENU_BUILD_DIR` to use a different build directory.

### Continuous integration

CI runs on pull requests and pushes to `master`. Manual runs are available once the workflow reaches the default branch.
CI builds and tests the app with Xcode 27.3 on GitHub's `xcode-27` runners. It uses ad-hoc signing without a developer certificate or signing secrets.
The live Spotifast test remains an explicit local check because CI has no signed-in music player.

SwiftLint checks correctness rules in `.swiftlint.yml`. Swift's formatter owns layout, with four-space indentation and a 120-column limit.
Run `./scripts/format.sh --write` to apply formatting, or `./scripts/format.sh --check` to check without changes.
Lint and formatting run on Ubuntu 24.04. CI installs the pinned SwiftLint and actionlint versions through mise and uses the runner's Swift toolchain for `swift format`.
Run `./scripts/test-ci.sh` to test with CI signing and locked Swift dependencies.
Use `./scripts/test-results.sh path/to/results.xcresult` to read an Xcode test summary.

`mise.toml` pins Node, actionlint, SwiftLint and OSV-Scanner for local and CI use.
Run `mise install node actionlint swiftlint osv-scanner` to install the tools. The mise shims select their pinned versions.
Run `./scripts/website.sh install` for a clean npm install, then `./scripts/website.sh build`.
Use `./scripts/website.sh preview` to preview the build at `http://localhost:4321/SpotMenu/`.
CI and Pages deployment use the same Node pin. Pull requests and forks build the website. Only `kmikiy/SpotMenu` deploys it to GitHub Pages.

The dependency workflow runs on the same events as CI and daily at 00:00 UTC.
OSV-Scanner 2.7.0 checks SwiftPM and website/npm dependencies in separate jobs, including transitive dependencies.
Each job fails on known vulnerabilities and uploads its own JSON report, even when the other job fails.
The daily schedule starts after the workflow reaches the default branch.
For the same scan locally, run `./scripts/audit.sh` after installing the tools with mise.
Use `./scripts/audit.sh swift` or `./scripts/audit.sh website` to scan one ecosystem.

### Spotifast

Keep Spotifast 0.17.1 or later open, then select **Spotifast** under **Settings → Player**.
SpotMenu displays the track, artist, artwork, playback progress, and liked state.
The playback controls, seek bar, and keyboard shortcuts also control Spotifast.
Liking uses your Spotifast sign-in and requires no separate Spotify login in SpotMenu.

**Automatic** selects a running player before an installed player.
The priority is Spotifast, Spotify, Apple Music, then Cider.

SpotMenu reads playback every two seconds through the documented Spotifast command-line interface.
An embedded XPC helper accesses the local control channel while SpotMenu keeps App Sandbox enabled.
The helper accepts only playback, seek, liking, and metadata commands. It does not run shell commands.
This helper requires distribution outside the Mac App Store.

If the connection fails, open Spotifast and select **Retry Connection** in SpotMenu preferences.
To test the installed Spotifast connection from the sandboxed app, load a track and run:

```sh
./scripts/test-spotifast.sh
```

This test reads playback and sends a command that preserves the current play or pause state.

## License

[MIT](LICENSE). SpotMenu isn’t affiliated with Spotify or Apple.
