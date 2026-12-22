# How Encore works

Encore is a Swift package with no outside code. AppKit owns the windows and menus, SwiftUI draws what's in them, and three separate programs do the heavy work.

```
Sources/Encore
├── App       the model that ties everything together, menus, menu bar, notifications, uninstaller
├── Core      links, formats, arguments, progress, song matching, names. No windows, no network
├── Engine    running programs, the queue, FFmpeg, searching, tools, history
├── Player    the stage: curtain, lights, songs and films
├── Phone     the small server for links from a phone, and its page
└── UI        the look and every screen
```

`Core` can be tested without a network or a window, and most of the tests live there.

## From link to file

1. **Read.** `Reader` runs `yt-dlp -J` once and keeps the answer for up to three hours, which is how long the addresses in it work. A title and picture from YouTube's quick preview are on screen long before that's done.
2. **Choose.** `MediaInfo` groups the versions by the short side of the picture, so an upright video is called 1080p too. For each size it prefers what a Mac can play: H.264 where it exists, then AV1 or VP9.
3. **Download.** `DownloadEngine` starts yt-dlp with the saved answer through `--load-info-json`, so the page isn't read again.
4. **Finish.** FFmpeg joins picture and sound, adds chapters, cover and details, or converts. Everything happens in a working folder on the same disk. The finished file is then moved into place in one step, so a half-written file never shows up in your folder.

## Why it's quick

- YouTube slows down a plain download of one long file. Asking for the file in parts avoids that, and Encore fetches eight parts at a time (`--concurrent-fragments 8` with `formats=dashy`).
- If a server refuses that, Encore goes on with one part at a time instead of starting over.
- The page is only read once per video.
- Songs from a playlist don't start yt-dlp to search. `SongFinder` asks YouTube Music directly, which takes a fraction of a second.

## Matching songs

`SpotifyPage` reads the public embed page of a song, album or playlist. It holds titles, artists, lengths and covers, and no sound. `SongFinder` searches YouTube Music, and `SongMatcher` compares each result:

- the title without additions such as "2011 Remaster", in any script
- the artists, in any order, with accents and "The" ignored
- the length, which has to be within a few seconds
- words that change what a recording is: live, remix, acoustic, karaoke, sped up. They have to be on both sides or on neither

A clear winner counts as matched. When it's close, Encore asks you. A wrong song is worse than a question.

## The tools

`HelperTools` installs yt-dlp, FFmpeg and Deno into `~/Library/Application Support/Encore/Tools`.

- FFmpeg and Deno are pinned to one version, and their SHA-256 sums are in the source.
- yt-dlp follows its newest release, because YouTube changes often. Its sum comes from the release's own list.
- Encore looks for a newer yt-dlp once a day. When downloads fail in a way that a newer version often fixes, it looks right away and tries again.
- Each program runs in a process group of its own, so stopping a download stops everything it started.

## The stage

`SongPlayer` plays through `AVAudioEngine` and always knows which moment is being heard. `LightScore` reads the same file at that moment, and an FFT splits it into bass, middle and treble. `LightBoard` softens those into light: bass swells the spot, the middle moves the side lamps, and treble makes the small ones sparkle. The lamps are drawn in a SwiftUI `Canvas` from pictures of light that are made once. `FilmPlayer` uses `AVPlayer` and samples the edges of the picture for the glow on the curtains.

## Links from a phone

`PhoneServer` is a very small web server on Network.framework, and it's off until someone turns it on.

- It only answers devices on the same network, by IPv4.
- The address holds a secret with 140 random bits. Anyone without it gets an empty 404, later each time.
- It checks the `Host` header, so another website can't reach it through the phone's browser, and it takes orders only from its own page.
- The page loads nothing from anywhere else.
- It never touches a file. All it can do is hand a link to the queue and say how far that is.

The connection isn't encrypted, because a Mac at home has no certificate that phones trust. On a network you share with strangers, leave it off.

## Building

```bash
./build.sh              # build/Encore.app
./build.sh --install    # build, copy to Applications, open
./build.sh --universal  # Apple silicon and Intel in one app
./build.sh --dmg        # also build/Encore.dmg
swift test --disable-xctest
```

The Command Line Tools are enough, with one catch: they come without the plug-ins for SwiftUI's `@State`, `@Observable` and `#Preview`. Encore uses its own `@LocalState` instead, so please don't bring those in. `swift test` needs the full Xcode app on some systems.

The app is signed ad hoc, for this Mac only. That's why macOS asks once before it opens a downloaded copy.

`scripts/snapshots.sh <folder>` photographs every screen with made-up content. `Design/` holds the scripts that draw the disk image and the pictures in the README.

### A new version

1. Raise `CFBundleShortVersionString` in `Resources/Info.plist`.
2. Add a section with that number to `CHANGELOG.md`.
3. Push to `main`. The release workflow builds the app for both kinds of Mac, checks it, and publishes the disk image.
