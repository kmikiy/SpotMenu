<img src="website/public/media/app-icon.png" width="72" alt="" align="left">

# SpotMenu

Spotify and Apple Music in your Mac’s menu bar.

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
- **A menu bar item that fits.** Show the title, the artist or both, in one line or two, with the width you choose. Long titles can scroll.
- **Media keys** that always control your music, even while a video plays in your browser.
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

## License

[MIT](LICENSE). SpotMenu isn’t affiliated with Spotify or Apple.
