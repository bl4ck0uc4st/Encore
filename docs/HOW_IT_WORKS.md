# How Encore works

Encore is a Swift package with no outside code. AppKit owns the windows and menus, SwiftUI draws what's in them, and three separate programs do the heavy work.

```
Sources/Encore
├── App       the model that ties everything together, menus, menu bar, notifications, uninstaller
├── Core      links, formats, arguments, progress, song matching, names. No windows, no network
├── Engine    running programs, the queue, FFmpeg, searching, tools, history, updates
├── Player    songs and films in the open air, and the skyline that follows the music
├── Trim      the video on the timeline: its preview, its pictures and its parts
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

## Trimming

**Watching before saving.** `PreviewSource` lists the ways a video can be played straight from YouTube, and `PreviewPlayer` takes the first that starts. Often there's a playlist made for Apple's players, or a small film with sound. When there are only separate files for picture and sound, AVPlayer can't open them together. `MovieIndex` then reads the index at the start of each file, which says where every few seconds lie, and `PairStream` hands AVPlayer a playlist that points to those bytes. Nothing is converted or kept.

**The film strip** shows the storyboards YouTube makes for its own player, sheets with many small pictures. The curve above it is YouTube's record of which moments people replay, and `Highlights` picks the best three.

**Picking.** `TrimPlan` holds the parts: always in order, never overlapping. `TimelineSpan` is the stretch of time the timeline shows. Both are plain values, so the tests can try every odd case.

**Cutting.** yt-dlp hands the part to FFmpeg, and FFmpeg fetches only the bytes it needs. It asks for ten megabytes at a time, because YouTube slows down longer answers.

- *Exact* writes the part again, so it can begin between two key pictures.
- *Quick* copies it from the key picture before, and a note in the file tells players where to begin.
- A tall or square film is cut from the full picture first and then scaled.
- Several parts are cut in the same way, so their pictures can be joined without writing them again. Their sound is written once more in one go. Otherwise each joint would add a tiny gap.

A part that comes out shorter than it should counts as failed, not as finished.

## Instagram

`InstagramReader` asks yt-dlp once, as `Reader` does for YouTube. Without a sign-in the answer leaves a lot out: how long a video is, how big, and what its finished films are made of. So Encore looks into the first bytes of each file with ffprobe, five at a time, which takes a fraction of a second. `InstagramAnswer` puts both together, and from there on a reel is a `MediaInfo` like any other video.

- Instagram keeps its largest pictures in VP9, which QuickTime and Photos don't open. `MediaKit` writes those again as H.264, with a data rate that follows the original's. A film that's H.264 already is taken as it is.
- The same film is often listed several times, and some posts have no sound at all. Both only show once you look into the files.
- In a post with several videos, each one is known by its place, as in `?img_index=3`. A download that's repeated the next day still finds the right one.
- Links from the Share button don't say which post they mean, so Encore follows them first.
- Hidden, private and deleted posts all get the same empty answer. That's why one message has to cover all three.
- Encore reuses an Instagram answer for up to three hours in memory. One answer covers a whole post. Refreshing replaces it for every item, and changing the Instagram browser clears the answers and invalidates pending reads. YouTube has its own browser setting.
- For a download, Encore gives yt-dlp a temporary copy of the requested video's metadata. It discards that copy after use and ignores any copy left over from a previous run. The phone and shortcut check the requested position before queueing a video.

## Matching songs

`SpotifyPage` reads the public embed page of a song, album or playlist. It holds titles, artists, lengths and covers, and no sound. `SongFinder` searches YouTube Music, and `SongMatcher` compares each result:

- the title without additions such as "2011 Remaster", in any script
- the artists, in any order, with accents and "The" ignored
- the length, which has to be within a few seconds
- words that change what a recording is: live, remix, acoustic, karaoke, sped up. They have to be on both sides or on neither

A clear winner counts as matched. When it's close, Encore asks you. A wrong song is worse than a question.

## The tools

`HelperTools` installs yt-dlp, FFmpeg and Deno into `~/Library/Application Support/Encore/Tools`.

- Setup begins on demand. Readers and queued downloads can wait for installation in the background.
- Encore runs each new tool in a staging folder before replacing an existing copy. Retries count only missing tools toward the download size.
- FFmpeg and Deno are pinned to one version, and their SHA-256 sums are in the source.
- yt-dlp follows its newest release, because YouTube changes often. Its sum comes from the release's own list.
- Encore looks for a newer yt-dlp once a day. When downloads fail in a way that a newer version often fixes, it looks right away and tries again.
- Each program runs in a process group of its own, so stopping a download stops everything it started.

## Updates

`Updater` asks GitHub for the newest release when Encore starts, every few hours while it's open, and when someone clicks **Check for Updates…**.

1. It fetches `Encore.dmg` and `Encore.dmg.sha256`, only ever from this project's releases, and throws the image away if the two don't match.
2. It opens the image out of sight and makes sure it holds Encore, in the version the release promises, with an intact signature, for a macOS this Mac has.
3. When Encore quits, or when someone clicks **Install and reopen**, the new app takes the place of the old one in a single step. If that fails, the old one stays.

On a disk image nothing can be replaced. `Mover` sees that at the start, offers to copy Encore to Applications, opens it there and ejects the disk. An update that was started from the disk image goes to Applications too.

The notes in the update window are the list from the release, which comes from `CHANGELOG.md`.

## The player

`SongPlayer` plays through `AVAudioEngine` and always knows which moment is being heard. `LightScore` reads the same file a few seconds ahead of the speakers, and an FFT splits it into bass, middle and treble, and into 30 finer steps from 42 Hz to 13 kHz. `LightBoard` softens those the way a warm lamp would: up quickly, down slowly. The steps become the towers of the skyline, bass swells the rings around the moon, and treble makes the stars twinkle.

`ScenePlan` works out where everything stands from the size of the window alone. What moves is drawn in a SwiftUI `Canvas`, and the sky and the meadow lie still behind and in front of it. The glow takes its colour from the cover. `FilmPlayer` uses `AVPlayer` and samples the edges of the picture for the light on the grass.

## The look

`UI/Theme.swift` holds every colour for light and dark, the typeface, and the buttons, cards and switches that all screens are made of. The typeface is DM Sans, and it comes with the app. The pictures of the valley are in `Resources/Scene`.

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

Local builds and the current GitHub release workflow use ad hoc signing. macOS can ask for confirmation before opening a downloaded copy.

To prepare a notarized disk image on a release Mac, install a Developer ID Application certificate with its private key and save a keychain profile with `xcrun notarytool store-credentials`. Keep credentials out of the repository. See [Apple's distribution guide](https://developer.apple.com/documentation/xcode/packaging-mac-software-for-distribution).

```bash
export ENCORE_SIGNING_IDENTITY='Developer ID Application: Your Name (TEAMID)'
export ENCORE_NOTARY_PROFILE='Encore'
./build.sh --universal --notarize
scripts/check_dmg.sh build/Encore.dmg --universal --designed
```

The flag enables the hardened runtime, signs the app and disk image, submits the image to Apple, and checks the stapled ticket. Only distribute the image after the command succeeds. The automated release builds its own image, so update that workflow before using it to publish notarized releases.

`scripts/test.sh` runs the tests and makes sure every one of them had its turn.

Tests can't press **Install and reopen** or hold a phone, so `scripts/tryout.sh` does that part with the real app: it moves Encore from its disk image, installs an update, quits, sends a link from a simulated iPhone, saves a reel, plays a song and a film, trims a video, and uninstalls. It takes Encore's settings with it, so it only runs on build machines. Start **Try it for real** on the Actions page.

`scripts/snapshots.sh <folder>` photographs every screen with made-up content. `Design/` holds the scripts that draw the rest:

- `make_art.py` draws the app icon, the meadow in the player and the window of the disk image.
- `make_reels.py` cuts the made-up reels and the little pictures on the timeline from the ones in `Demo/`.
- `readme.py <folder>` turns the photographs into the pictures in the README.
- `even_digits.py` gives DM Sans digits of even width, so running numbers don't jitter.

### A new version

1. Raise `CFBundleShortVersionString` and `CFBundleVersion` in `Resources/Info.plist`. Match the fallback in `AppInfo.version`.
2. Add a section with that number to `CHANGELOG.md`, as a list like the ones there, with a sentence or two for each point. Everyone sees it in the update window.
3. Stage any new build inputs. Run `python3 scripts/homebrew_source.py --update` and include `Casks/encore.rb` in the release commit. Run the script without `--update` to check the version and digest.
4. The release workflow on `main` tests and publishes the universal disk image, the source ZIP and their SHA-256 files. Once the assets are available, make sure the cask on the repository's default branch matches the release. Homebrew reads that branch when someone adds the tap.

### How Homebrew installs Encore

The repository doubles as a [Homebrew tap](https://docs.brew.sh/Taps). Using the explicit Git URL lets the tap live alongside Encore. The cask downloads `Encore-source.zip` for the pinned version. The ZIP uses fixed file dates, permissions and ordering to make its SHA-256 reproducible across machines. It includes the Swift package, its resources, tests, license and build scripts. The cask itself stays outside the archive.

Homebrew runs `build.sh --temporary` in its staging folder. Swift builds for the current Mac, the script verifies the resulting bundle and discards its temporary build files, and Homebrew moves the app into the chosen Applications folder. The cask declares `auto_updates true` so Encore can keep using its own updater.
