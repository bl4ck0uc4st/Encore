# Encore user guide

Everything Encore does, in the order you're likely to need it. Short on time? The [README](../README.md) has the quick version.

- [The first start](#the-first-start)
  - [Disk image](#disk-image)
  - [Homebrew](#homebrew)
- [Home](#home)
- [Four ways to give it a link](#four-ways-to-give-it-a-link)
- [Search instead of a link](#search-instead-of-a-link)
- [Video](#video)
- [Audio](#audio)
- [Trim](#trim)
- [Playlists and channels](#playlists-and-channels)
- [Spotify](#spotify)
- [Instagram](#instagram)
- [Downloads](#downloads)
- [The player](#the-player)
- [Send links from your phone](#send-links-from-your-phone)
- [From any app](#from-any-app)
- [Settings](#settings)
- [Updates](#updates)
- [Speed](#speed)
- [When something goes wrong](#when-something-goes-wrong)
- [Uninstall](#uninstall)

## The first start

Choose one installation method. Both need macOS 14 Sonoma or later. If you already have Encore in Applications, use **Encore → Check for Updates…**.

### Disk image

1. Open [Encore.dmg](https://github.com/bl4ck0uc4st/Encore/releases/latest/download/Encore.dmg) from your Downloads folder.
2. Drag the Encore icon on the left onto the Applications folder on the right. Wait while Finder copies it.
3. Eject the Encore disk in Finder. In Finder, press **⇧⌘A** to open Applications and double-click **Encore**.

<p><img src="images/disk-image.png" width="660" alt="Drag Encore onto Applications, then open the copy in Applications."></p>

**If macOS can't verify Encore**, dismiss the alert. The disk image uses local signing and hasn't been notarized by Apple. Confirm that it came from the [official release page](https://github.com/bl4ck0uc4st/Encore/releases/latest). If you trust the download, open **System Settings → Privacy & Security**. Under **Security**, find Encore, click **Open Anyway** and confirm. If the button is missing, try opening Encore from Applications again. If macOS reports malware or a damaged file, stop and delete the download. [Apple's instructions](https://support.apple.com/en-us/102445)

If you open Encore straight from the disk image, it offers to move to Applications and ejects the disk when it's done.

<p><img src="images/move.webp" width="430" alt="A window that asks whether to move Encore to Applications"></p>

### Homebrew

Install [Homebrew](https://brew.sh/) and Apple's Command Line Tools 16 or later. If the tools are missing, run `xcode-select --install` and finish Apple's installer first. Then paste this line into Terminal.

```bash
brew tap bl4ck0uc4st/encore https://github.com/bl4ck0uc4st/Encore.git && brew install --cask bl4ck0uc4st/encore/encore
```

The first command adds Encore's repository as a [Homebrew tap](https://docs.brew.sh/Taps). The second installs only the Encore cask. Homebrew checks the source archive's SHA-256, builds the app on your Mac and moves it into Applications. Open **Encore** there once the build finishes.

- **Encore already exists** — Keep using your existing copy and its built-in updater. To switch to Homebrew, quit Encore and move only the old app to the Trash in Finder before installing.
- **Updates** — Encore updates itself from GitHub. If you prefer to build each release locally, turn off automatic updates under **Settings → General**, then use `brew update && brew upgrade --cask --greedy bl4ck0uc4st/encore/encore`.
- **Removal** — Quit Encore and run `brew uninstall --cask bl4ck0uc4st/encore/encore`. This leaves settings, history, tools and downloads on your Mac. To remove the tap as well, run `brew untap bl4ck0uc4st/encore`.

### Set up downloads

Encore needs three free programs: **yt-dlp** reads links and downloads, **FFmpeg** joins picture and sound, and **Deno** runs the checks YouTube asks for. Encore gets them from their makers on GitHub, compares each one with its published fingerprint, and keeps them in its own folder. That's about 130 MB, once. Nothing else on your Mac changes and you don't need a password.

<p><img src="images/setup.webp" width="430" alt="The setup window with a line for each of the three tools"></p>

Explore the app first, or click **Set up downloads** at the top. Opening a link or searching also brings up setup. Choose **Get the tools** and then **Continue in background**. Encore picks up your request when the tools are ready. **Not now** dismisses the request. If setup stops, **Retry setup** only fetches what's missing.

If you like to start apps from the Desktop, turn on **Keep an icon on the Desktop** in the same window, or later under Settings, General. macOS asks once whether Encore may use the Desktop. When you drag that icon to the Trash, only the icon goes. Encore stays in Applications until you [uninstall](#uninstall) it.

## Home

<p><img src="images/home.webp" width="820" alt="The home page with the valley, six things to do and what was saved last"></p>

Encore opens here. Paste a link or type a search in the top bar. The six cards take you to the main features. **Recent** shows what's on its way and what you saved last. Click a picture to play it.

The switch at the bottom of the sidebar changes between light and dark. If you'd rather let your Mac decide, choose that under Settings, General, **Appearance**.

## Four ways to give it a link

- **Paste.** Copy a link, open Encore and click **Paste** at the top, or press <kbd>⌘</kbd> <kbd>V</kbd>.
- **Drop.** Drag a link from your browser anywhere onto the window.
- **Take the offer.** When you switch to Encore with a link on your clipboard, it offers to use it. It never opens one by itself.
- **Type.** <kbd>⌘</kbd> <kbd>L</kbd> puts the cursor in the field.

Links from YouTube, YouTube Music, Shorts, Instagram and Spotify open in the right section. Links from many other video sites work too, because yt-dlp knows them.

Nothing downloads until you press the button.

## Search instead of a link

Type a few words in the same field and press <kbd>Return</kbd>. **Video** looks on YouTube and **Audio** on YouTube Music.

<p><img src="images/search.webp" width="820" alt="Search results for night skies, with pictures, lengths and view counts"></p>

- Click a result, or pick it with the arrow keys and press <kbd>Return</kbd>, to see every quality and format.
- Press the round button, or <kbd>⌘</kbd> <kbd>Return</kbd>, to download it right away with your usual quality.
- <kbd>Esc</kbd> brings you back to the results.

## Video

<p><img src="images/video.webp" width="820" alt="The Video screen with a list of qualities and file sizes"></p>

Each row is one size, and the number on the right is how big the file will be, sound included. **Best for Mac** marks the largest one that plays everywhere on your Mac.

**Show every version** lists each version YouTube has of that video, with its codec, frame rate, HDR and data rate. Pick one when you know exactly what you want.

| Choice | What it does |
| --- | --- |
| **MP4** | Opens in every Mac app up to 1080p |
| **MKV** | Keeps the best picture and sound without converting |
| **WebM** | For browsers and web pages |
| **Chapters and cover** | Puts both inside the file |
| **Subtitles** | Adds the ones in your language, set in Settings |
| **Skip sponsors** | Leaves out parts that viewers marked in SponsorBlock |

Only need a part, or a GIF of it? Click **Trim** below the title, and the video goes [on the timeline](#trim).

**About 1440p, 4K and 8K:** YouTube only has these in newer formats. Which ones QuickTime opens depends on your Mac. When yours can't, Encore says so and offers to convert the file. That takes a while, because the whole picture is written again. IINA and VLC play the file as it is.

## Audio

<p><img src="images/audio.webp" width="820" alt="The Audio screen with eight formats"></p>

**M4A** is the sound as YouTube stores it. It isn't converted, so it's quick and as good as it gets. The others are there for players and apps that need them. YouTube's sound is already compressed, so FLAC or WAV make a bigger file, not a better one.

- **Cover and details** adds title, artist, album and picture. The cover is cut square.
- **One song per chapter** turns a full album or a mix into numbered songs in a folder. It shows up when the video has chapters.
- **Cut talking and sponsors** removes the parts without music that viewers marked.
- **Ringtone** saves up to 40 seconds as an .m4r file with a soft start and end. Drag the two handles to the part you like. Then connect your iPhone, open it in Finder and drag the file onto it.
- **Trim** below the title is for any other part. It works for sound as it does for videos.

## Trim

<p><img src="images/trim.webp" width="820" alt="The Trim screen: a video, its pictures on a timeline below, and a frame around the part that will be saved"></p>

Paste a link here, or click **Trim** next to a video you've opened. The whole video lies on a timeline, and only what you pick from it is downloaded. What you see and hear before that is a preview.

**Pick your part** in the way you like best:

- **Drag the two ends** of the film. Near a chapter they click into place.
- **Let it play** with <kbd>Space</kbd>, and press <kbd>I</kbd> where your part starts and <kbd>O</kbd> where it ends.
- **Type the times** on the right, down to the millisecond.
- **Click a chapter**, or one of the three moments people replay most.
- **Search the words.** When a video has subtitles, everything that's said is listed under **Words**. Click a line to go there. **Start** and **End** next to it set your part.
- **Bring a moment along.** A link with a time in it, such as `&t=95s`, opens there, with the next 30 seconds picked.

**Keep several parts.** <kbd>S</kbd> splits a part where the playhead is, so you can take something out of the middle. Beside a part, the same key adds another one. **One file with all parts** joins them, and without it each part becomes a file of its own. Under **Chapters**, one button makes a file of every chapter.

**Look closer.** Pinch, turn a mouse wheel, or press <kbd>+</kbd> and <kbd>-</kbd>. The thin line at the bottom shows where you are. The arrow keys go one second, five with <kbd>⇧</kbd>, and one frame with <kbd>⌥</kbd>.

| Choice | What it does |
| --- | --- |
| **Video**, **Sound** or **GIF** | What your part becomes. Sound comes in every format of the Audio section, and a GIF is 30 seconds long at most |
| **The three shapes** | As it is, upright with 1080 by 1920 for Shorts, Reels and TikTok, or square. Drag the bright frame in the preview to what matters |
| **Exact** | Re-encodes the selection for precise cuts. Frame stepping uses the selected video's reported frame rate, or 30 fps if unknown. Steps are approximate on variable-rate videos |
| **Quick** | Keeps the original picture and is done in seconds. Some apps show a moment before the start |

The part that's picked plays over and over, so you hear whether it starts in the right place. <kbd>L</kbd> turns that off and <kbd>M</kbd> mutes it.

Now and then YouTube doesn't hand out a preview. Then you see the pictures of the timeline in its place, and everything else works as usual.

## Playlists and channels

Open a playlist or a channel and tick what you want. **Find** narrows the list. The quality you pick is the most you get: a video that only exists in 720p is saved in 720p. The files land in a folder with the playlist's name, numbered in order.

A link to a video inside a playlist opens the video. **Get the whole playlist** is one click away.

## Spotify

<p><img src="images/spotify.webp" width="820" alt="A Spotify playlist with a match for every song"></p>

Paste a link to a song, album, playlist or artist. You can also select songs in the Spotify app, copy them and paste them into Encore. That's the way to go for more than 100 songs, because Spotify's public pages stop there.

Encore doesn't take sound from Spotify. It reads the titles, artists, lengths and covers and looks for the same recording on YouTube Music. Next to each song it says how that went:

| Sign | Meaning |
| --- | --- |
| **Matched** | Title, artist and length agree |
| **Check match** | Something is slightly off, such as the length. Click it, listen, and pick the right one |
| **Paste a link** | Nothing came up. Give it a YouTube link for this song |
| **Look again** | The search didn't get an answer |

Live versions, covers, karaoke and sped-up versions are only picked when the song on Spotify is one too. Songs keep Spotify's title, artist, album, number and cover.

**Playlist file** also saves an .m3u8 file, so other players keep the order.

## Instagram

<p><img src="images/instagram.webp" width="820" alt="The Instagram screen: an upright reel on the left, its caption and three sizes on the right"></p>

Paste a link to a reel, or to a post with videos. In the Instagram app, tap **Share** and then **Copy link**. Then choose whether you want the **Video** or **Only the sound**.

- **Video** lists every size Instagram has. **Best picture** is the highest resolution. If it needs conversion, **Saves faster** marks the largest size Encore can save without converting it.
- **Only the sound** comes in every format of the [Audio](#audio) section, with the first words of the caption as its title, the account as the artist, and the cover. **M4A** is the sound as Instagram stores it. For a ringtone, drag the two handles to the part you like.
- **Trim** below the picture puts the reel [on the timeline](#trim), for a shorter part, a square one or a GIF. Silent videos have no audio export.
- **Refresh** next to the link, or <kbd>⌘</kbd> <kbd>R</kbd>, asks Instagram for fresh links and timing. If Encore couldn't read the length, click **Refresh link** to try again. Edits stay with the same video.
- **Copy the caption** puts its whole text on your clipboard.

<p><img src="images/instagram-post.webp" width="820" alt="A post with four videos, three of them ticked"></p>

**A post with several videos** shows them side by side. Tick the ones you want and pick a quality limit. The estimate beside Download changes with your choices and tells you if it covers only some of the videos. Click **Open** to inspect one or trim it. Going back keeps your picks and quality limit. When you save several, Encore numbers them in order in a folder with the caption and post ID. Photos are left out.

**When Instagram wants a sign-in.** Public posts usually work without one. A post may be private, require a sign-in or have been removed. If it opens in your browser, click **Use my sign-in from a browser** and pick that browser. **Sign-in settings** takes you to Settings → Downloads. Changing browsers clears the previous Instagram results. Refresh the link to load it again.

Stories and whole profiles don't work. Open the reel or the post itself and copy its link.

## Downloads

<p><img src="images/downloads.webp" width="820" alt="Five downloads in progress, and what was saved below them"></p>

What's on its way is at the top, with its speed and the time left. What you saved is below, by day, as pictures or as a list. **Active** and **Finished** show only one of the two, and **Find** looks through everything you saved.

- **Pause** and **resume** one or all of them. <kbd>⌘</kbd> <kbd>.</kbd> does it for all.
- Quit whenever you like. Unfinished downloads wait and go on where they stopped.
- Drag a finished picture into Finder, Mail or any other app. That's the file itself.
- Click the picture to play it, or right-click for more, such as **Add to Apple Music**.
- **Clear list** only empties the list. Your files stay in their folders.

The Dock icon and the menu bar show how far everything is, and macOS tells you when it's done.

## The player

<p><img src="images/player.webp" width="820" alt="A song's cover as the moon over a meadow, with a skyline that moves with the music"></p>

Click the picture of anything you saved and the player opens.

- **Songs:** the cover comes up like the moon, in a glow of its own colour. The towers behind the hills are what you're hearing, with the deepest tones in the middle and the highest at the sides.
- **Playlists:** **Up next** shows the songs in their order. Click one to jump to it. Shuffle mixes what's still to come, and repeat starts over at the end.
- **Films** run on a big screen in the meadow. The button with the two arrows makes them as large as the window.
- After the last one, the player asks **Encore?** One click plays it again.

<p><img src="images/film.webp" width="820" alt="A film on a screen in the meadow"></p>

**Encore** at the top left, or <kbd>Esc</kbd>, brings you back to the app. Music plays on, and a small card in the sidebar shows what's playing. Films wait for you.

<kbd>Space</kbd> plays and pauses, <kbd>←</kbd> and <kbd>→</kbd> skip five seconds, and <kbd>⌘</kbd> <kbd>←</kbd> and <kbd>⌘</kbd> <kbd>→</kbd> change the song. The play keys on your keyboard and headphones work too. If you've turned on **Reduce motion** in System Settings, everything moves slowly and nothing flashes.

MKV and WebM files open in your usual player instead, because macOS can't play them by itself.

## Send links from your phone

<p><img src="images/phone.webp" width="560" alt="A code to scan, with three steps beside it"></p>

1. In Encore, click **From your phone** in the sidebar and turn it on.
2. Scan the code with your phone's camera and open the page.
3. Add that page to your Home Screen. You won't need the code again.
4. Copy a link in any app, paste it there and tap **Send**. The page shows how far your Mac is.

On an iPhone you can also make a shortcut once and then send links from the Share menu. **Use the Share menu** shows how.

Your phone and your Mac have to be on the same Wi-Fi, and Encore has to be open. The connection stays inside your network. The address holds a long random code, and Encore doesn't answer anyone who doesn't know it. **Make a new code** locks out every phone that had the old one. It's off until you turn it on.

If the page doesn't open, click **It doesn't open on my phone**. Usually it's a guest network, a VPN on the phone, or the Mac's firewall. [Send links from your phone](PHONE.md) has every step, the Share menu shortcut, and what keeps it private.

## From any app

- **Shortcut:** copy a link anywhere and press <kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>E</kbd>. A small card in the corner tells you that it's downloading, with your usual quality.
- **Menu bar:** the icon shows what's running and downloads the copied link.
- **Buttons for your browser:** click **Set up…** under Settings, General. A page opens with two buttons that you drag to your bookmarks bar. **Save with Encore** opens the video you're watching, and **Trim with Encore** puts it on the timeline at the moment you're at.
- **Shortcuts and other apps:** open `encore://add?url=` or `encore://trim?url=` followed by the address. Encore opens the link and waits for you.

## Settings

| Page | What's there |
| --- | --- |
| **General** | Updates, light or dark, folders, icons in the menu bar and on the Desktop, the shortcut, buttons for your browser, offers for copied links, messages, Apple Music |
| **Downloads** | Your usual quality and format, subtitle language, how many at once, a speed limit, the sign-in from your browser |
| **Tools** | Versions of the download tools, reinstalling, nightly builds |
| **About** | Version, links and the uninstall button |

**Sign-in** lets yt-dlp use the sign-in of a browser on this Mac for videos that need an account. There's one choice for Instagram and one for YouTube and other sites, and each site only sees its own. Leave them off when you don't need them, because YouTube and Instagram may limit accounts that download a lot. Safari also needs **Full Disk Access** for Encore, in System Settings under Privacy & Security.

## Updates

<p><img src="images/update.webp" width="430" alt="A window that says a new version is ready, with what's new in it"></p>

Encore looks for a new version when it starts and every few hours. When there is one, the words at the top right change to **Update ready**. It's fetched in the background and compared with its published fingerprint, and goes in when you quit. Click those words to see what's new, or to put it in right away with **Install and reopen**. Downloads carry on afterwards, and your settings and history stay as they are.

- **Look now:** choose **Encore → Check for Updates…**, click the words at the top right, or use the button under Settings, General.
- **Decide yourself:** turn off **Install updates automatically**, in the same place. Encore still tells you, but fetches nothing until you say so.
- **Not in Applications yet?** An app can't replace itself on a disk image. Encore offers to move to Applications first, and an update you've already started goes there by itself.
- **Version 1.0** can't update itself yet. Download the disk image once more and drag Encore onto Applications.

If macOS doesn't let Encore replace itself, allow it in System Settings under **Privacy & Security → App Management** and try again. After an update, macOS may ask again for things you've allowed before, such as Full Disk Access.

The three download tools are looked after separately, once a day. YouTube changes often, and they're what has to keep up.

## Speed

Encore asks for eight parts of each file at once, reads the page only once, and works on several downloads together: three videos and up to six songs. Usually your connection is what sets the pace.

If you'd rather keep some of it for other things, set a **Speed limit** under Settings, Downloads.

## When something goes wrong

Encore says what happened and what to do next. The usual ones:

| Message | What helps |
| --- | --- |
| YouTube wants proof you're a person | Wait a while. A VPN or a shared connection often causes this. The browser's sign-in helps too |
| This one only plays when you're signed in | Turn on the browser's sign-in in Settings |
| Instagram won't show this one | If it opens in your browser, use [your sign-in from there](#instagram). Otherwise it's gone or private |
| Instagram wants a pause | Wait a while before you open more links. The browser's sign-in helps too |
| YouTube refused this download | Try again in a moment. Encore has already tried another way |
| YouTube changed something | Settings, Tools, **Check for updates**. If the newest tools don't help yet, turn on nightly builds |
| A download tool is missing or damaged | Settings, Tools, **Reinstall** |
| There isn't enough space on this disk | A video needs about twice its size while it's being put together |

**Copy details** puts the technical part on your clipboard. Paste it into [an issue](https://github.com/bl4ck0uc4st/Encore/issues/new/choose) if you want help.

## Uninstall

If you installed with Homebrew, use the [Homebrew removal steps](#homebrew) to keep its installation records in sync.

<p><img src="images/uninstall.webp" width="430" alt="The uninstall window with everything it removes"></p>

Choose **Encore → Uninstall Encore…** in the menu bar, or use the button under Settings, About. Encore moves itself to the Trash and removes its icon on the Desktop, its tools, history and settings. Your videos and songs stay, unless you tick them. Then they go to the Trash too, where you can still get them back.
